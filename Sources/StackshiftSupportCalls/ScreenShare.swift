#if os(iOS)
  import CoreMedia
  import ReplayKit
  import UIKit
  import WebRTC

  @MainActor
  final class ScreenShare {
    private let recorder = RPScreenRecorder.shared()
    private let source: RTCVideoSource
    private let capturer: RTCVideoCapturer
    private let onSystemStop: () -> Void
    private var observation: NSKeyValueObservation?
    private var running = false
    private(set) var track: RTCVideoTrack?
    var transceiver: RTCRtpTransceiver?
    var mid: String?

    init(factory: RTCPeerConnectionFactory, onSystemStop: @escaping () -> Void) {
      source = factory.videoSource(forScreenCast: true)
      capturer = RTCVideoCapturer(delegate: source)
      track = factory.videoTrack(with: source, trackId: "screen")
      self.onSystemStop = onSystemStop
      let bounds = UIScreen.main.bounds.size
      let longSide: Int32 = 1280
      let ratio = min(bounds.width, bounds.height) / max(bounds.width, bounds.height)
      let shortSide = Int32((CGFloat(longSide) * ratio).rounded())
      let portrait = bounds.height >= bounds.width
      source.adaptOutputFormat(
        toWidth: portrait ? shortSide : longSide, height: portrait ? longSide : shortSide, fps: 15)
    }

    func start() async throws {
      guard recorder.isAvailable else { throw CallMediaError.screenShareUnavailable }
      recorder.isMicrophoneEnabled = false
      recorder.isCameraEnabled = false
      let source = source
      let capturer = capturer
      do {
        try await recorder.startCapture { sample, type, error in
          guard error == nil, type == .video, CMSampleBufferDataIsReady(sample),
            let pixels = CMSampleBufferGetImageBuffer(sample)
          else { return }
          let time = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sample))
          let frame = RTCVideoFrame(
            buffer: RTCCVPixelBuffer(pixelBuffer: pixels), rotation: ._0,
            timeStampNs: Int64(time * 1_000_000_000))
          source.capturer(capturer, didCapture: frame)
        }
      } catch {
        throw CallMediaError.screenShareUnavailable
      }
      running = true
      observation = recorder.observe(\.isRecording, options: [.new]) { [weak self] recorder, _ in
        let recording = recorder.isRecording
        Task { @MainActor in
          guard let self, self.running, !recording else { return }
          self.running = false
          self.onSystemStop()
        }
      }
    }

    func stop() {
      observation = nil
      track?.isEnabled = false
      guard running else { return }
      running = false
      recorder.stopCapture(handler: nil)
    }
  }
#endif
