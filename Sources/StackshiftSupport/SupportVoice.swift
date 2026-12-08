import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

@MainActor final class SupportVoiceRecorder: NSObject, ObservableObject, AVAudioRecorderDelegate {
  enum Phase: Equatable { case idle, requesting, recording, uploading }
  static let limit: TimeInterval = 300
  @Published private(set) var phase = Phase.idle
  @Published private(set) var seconds: TimeInterval = 0
  @Published private(set) var failed = false
  @Published private(set) var file: URL?
  private var recorder: AVAudioRecorder?
  private var ticker: Task<Void, Never>?
  private var upload: Task<Void, Never>?
  private var deliver: (@MainActor (URL) async -> Bool)?
  private var generation = 0
  var canRetry: Bool { file.map { FileManager.default.fileExists(atPath: $0.path) } ?? false }

  func start(_ deliver: @escaping @MainActor (URL) async -> Bool) {
    cancel()
    self.deliver = deliver
    phase = .requesting
    let token = generation
    Task {
      let granted = await Self.permission()
      guard token == generation else { return }
      guard granted else {
        phase = .idle
        failed = true
        return
      }
      begin()
    }
  }
  func stop() {
    guard phase == .recording else { return }
    recorder?.stop()
  }
  func retry() {
    guard canRetry else { return }
    send()
  }
  func cancel() {
    generation += 1
    ticker?.cancel()
    upload?.cancel()
    if let recorder {
      recorder.delegate = nil
      recorder.stop()
      recorder.deleteRecording()
      Self.deactivate()
    }
    recorder = nil
    if let file { try? FileManager.default.removeItem(at: file) }
    file = nil
    seconds = 0
    failed = false
    phase = .idle
  }
  private func begin() {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(
      "voice-note-\(Self.stamp()).m4a")
    do {
      #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
        try session.setActive(true)
      #endif
      let recorder = try AVAudioRecorder(
        url: url,
        settings: [
          AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1,
          AVEncoderBitRateKey: 64_000,
        ])
      recorder.delegate = self
      guard recorder.record(forDuration: Self.limit) else { throw SupportError.invalidResponse }
      self.recorder = recorder
      seconds = 0
      phase = .recording
      ticker = Task { [weak self] in
        while !Task.isCancelled {
          guard let self, let recorder = self.recorder else { return }
          if recorder.isRecording { self.seconds = min(Self.limit, recorder.currentTime) }
          try? await Task.sleep(for: .milliseconds(250))
        }
      }
    } catch {
      try? FileManager.default.removeItem(at: url)
      Self.deactivate()
      phase = .idle
      failed = true
    }
  }
  private func finished(_ url: URL, _ success: Bool) {
    guard recorder?.url == url else { return }
    ticker?.cancel()
    recorder = nil
    Self.deactivate()
    let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    guard success, size > 0, size <= SupportAttachmentPolicy.maximumVoiceBytes else {
      try? FileManager.default.removeItem(at: url)
      phase = .idle
      failed = true
      return
    }
    file = url
    send()
  }
  private func send() {
    guard let file, let deliver else { return }
    phase = .uploading
    failed = false
    let token = generation
    upload = Task {
      let sent = await deliver(file)
      guard token == generation else { return }
      if sent {
        try? FileManager.default.removeItem(at: file)
        self.file = nil
        seconds = 0
      } else {
        failed = true
      }
      phase = .idle
    }
  }
  nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
    let url = recorder.url
    Task { @MainActor in self.finished(url, flag) }
  }
  nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
    let url = recorder.url
    Task { @MainActor in self.finished(url, false) }
  }
  private static func permission() async -> Bool {
    #if os(iOS)
      if #available(iOS 17.0, *) { return await AVAudioApplication.requestRecordPermission() }
      return await withCheckedContinuation { continuation in
        AVAudioSession.sharedInstance().requestRecordPermission { continuation.resume(returning: $0) }
      }
    #else
      return await AVCaptureDevice.requestAccess(for: .audio)
    #endif
  }
  private static func deactivate() {
    #if os(iOS)
      try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    #endif
  }
  private static func stamp() -> String {
    ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportVoicePanel: View {
  @ObservedObject var voice: SupportVoiceRecorder
  @Environment(\.supportPalette) private var palette
  let locale: SupportLocale
  var body: some View {
    let copy = SupportCopy(locale: locale)
    if voice.phase == .recording {
      HStack(spacing: 8) {
        SupportPulseDot()
        Text(verbatim: "\(SupportCopy.clock(voice.seconds)) / \(SupportCopy.clock(SupportVoiceRecorder.limit))")
          .font(SupportFont.label).monospacedDigit().foregroundStyle(palette.fg)
        Spacer(minLength: 0)
        Button { voice.cancel() } label: {
          Text(copy(.cancel)).font(SupportFont.label.weight(.semibold)).foregroundStyle(palette.fg2)
            .padding(.horizontal, 12)
            .frame(minHeight: SupportStyle.control)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(copy(.cancelRecording))
        Button { voice.stop() } label: {
          Text(copy(.send)).font(SupportFont.label.weight(.semibold)).foregroundStyle(palette.onAccent)
            .padding(.horizontal, 14)
            .frame(minHeight: 32)
            .background(palette.accent, in: Capsule())
            .frame(minHeight: SupportStyle.control)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(copy(.sendVoice))
      }
      .padding(.leading, 6)
    }
    if voice.phase == .uploading {
      Text(copy(.sendingVoice)).font(SupportFont.label).foregroundStyle(palette.muted)
        .padding(.horizontal, 6)
        .accessibilityAddTraits(.updatesFrequently)
    }
    if voice.failed {
      VStack(alignment: .leading, spacing: 8) {
        HStack(alignment: .top, spacing: 8) {
          SupportIconView(.alert, size: 16, stroke: 1.8).foregroundStyle(palette.danger)
          Text(copy(.voiceFailed)).font(SupportFont.label).foregroundStyle(palette.danger)
            .fixedSize(horizontal: false, vertical: true)
        }
        HStack(spacing: 8) {
          if voice.canRetry {
            Button { voice.retry() } label: {
              Text(copy(.retry)).font(SupportFont.label.weight(.semibold)).foregroundStyle(palette.fg)
                .padding(.horizontal, 12)
                .frame(minHeight: 32)
                .overlay(Capsule().strokeBorder(palette.strong))
                .frame(minHeight: SupportStyle.control)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
          }
          Button { voice.cancel() } label: {
            Text(copy(.cancel)).font(SupportFont.label.weight(.semibold)).foregroundStyle(palette.fg2)
              .padding(.horizontal, 12)
              .frame(minHeight: SupportStyle.control)
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
        }
      }
      .padding(.horizontal, 12)
      .padding(.top, 10)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(palette.surface, in: RoundedRectangle(cornerRadius: SupportStyle.radius, style: .continuous))
      .overlay(
        RoundedRectangle(cornerRadius: SupportStyle.radius, style: .continuous).strokeBorder(palette.danger))
      .accessibilityElement(children: .contain)
    }
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportPulseDot: View {
  @Environment(\.supportPalette) private var palette
  @State private var dim = false
  var body: some View {
    Circle().fill(palette.danger).frame(width: 8, height: 8)
      .opacity(dim ? 0.35 : 1)
      .animation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: dim)
      .onAppear { dim = true }
      .accessibilityHidden(true)
  }
}

@MainActor final class SupportVoicePlayer: NSObject, ObservableObject, AVAudioPlayerDelegate {
  nonisolated static let bars = 22
  @Published private(set) var heights: [Double]?
  @Published private(set) var duration: TimeInterval = 0
  @Published private(set) var position: TimeInterval = 0
  @Published private(set) var playing = false
  @Published private(set) var started = false
  @Published private(set) var failed = false
  private var player: AVAudioPlayer?
  private var ticker: Task<Void, Never>?

  func load(client: StackshiftSupportClient, file: SupportAttachment) async {
    guard player == nil, !failed else { return }
    do {
      let data = try await client.downloadAttachment(id: file.id)
      try Task.checkCancellation()
      let type = UTType(mimeType: file.declaredContentType)?.preferredFilenameExtension ?? "m4a"
      let decoded = try await Task.detached { try Self.levels(data, type: type) }.value
      let player =
        file.declaredContentType == "audio/mp4"
        ? try AVAudioPlayer(data: data, fileTypeHint: AVFileType.m4a.rawValue)
        : try AVAudioPlayer(data: data)
      player.delegate = self
      player.prepareToPlay()
      self.player = player
      duration = player.duration > 0 ? player.duration : decoded.duration
      heights = decoded.heights
    } catch {
      if !Task.isCancelled { failed = true }
    }
  }
  func toggle() {
    guard let player else { return }
    if playing {
      player.pause()
      playing = false
      ticker?.cancel()
      return
    }
    #if os(iOS)
      let session = AVAudioSession.sharedInstance()
      if session.category != .playAndRecord { try? session.setCategory(.playback) }
      try? session.setActive(true)
    #endif
    guard player.play() else { return }
    playing = true
    started = true
    ticker?.cancel()
    ticker = Task { [weak self] in
      while !Task.isCancelled {
        guard let self, let player = self.player else { return }
        self.position = player.currentTime
        try? await Task.sleep(for: .milliseconds(50))
      }
    }
  }
  func seek(_ fraction: Double) {
    guard let player, duration > 0 else { return }
    let time = min(max(fraction, 0), 1) * duration
    player.currentTime = time
    position = time
    started = true
  }
  func pause() {
    guard playing else { return }
    toggle()
  }
  private func ended() {
    ticker?.cancel()
    playing = false
    started = false
    position = 0
    player?.currentTime = 0
  }
  nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
    Task { @MainActor in self.ended() }
  }
  nonisolated static func levels(_ data: Data, type: String) throws -> (heights: [Double], duration: TimeInterval) {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("voice-\(UUID().uuidString).\(type)")
    try data.write(to: url, options: .atomic)
    defer { try? FileManager.default.removeItem(at: url) }
    let audio = try AVAudioFile(forReading: url)
    let format = audio.processingFormat
    let total = audio.length
    guard total > 0, format.sampleRate > 0,
      let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 32_768)
    else { throw SupportError.invalidResponse }
    var sums = [Double](repeating: 0, count: bars)
    var counts = [Int](repeating: 0, count: bars)
    var frame: AVAudioFramePosition = 0
    while frame < total {
      try audio.read(into: buffer)
      let length = Int(buffer.frameLength)
      guard length > 0, let channels = buffer.floatChannelData else { break }
      for index in 0..<length {
        let bucket = min(bars - 1, Int((frame + AVAudioFramePosition(index)) * AVAudioFramePosition(bars) / total))
        var sample: Double = 0
        for channel in 0..<Int(format.channelCount) { sample += Double(channels[channel][index]) }
        sample /= Double(max(1, format.channelCount))
        sums[bucket] += sample * sample
        counts[bucket] += 1
      }
      frame += AVAudioFramePosition(length)
    }
    let rms = zip(sums, counts).map { $1 > 0 ? ($0 / Double($1)).squareRoot() : 0 }
    let peak = rms.max() ?? 0
    let heights = rms.map { peak > 0 ? 4 + 18 * $0 / peak : 4 }
    return (heights, Double(total) / format.sampleRate)
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportVoiceNote: View {
  let client: StackshiftSupportClient
  let file: SupportAttachment
  let outgoing: Bool
  let locale: SupportLocale
  @StateObject private var player = SupportVoicePlayer()
  @Environment(\.supportPalette) private var palette
  private let width: CGFloat = CGFloat(SupportVoicePlayer.bars) * 3 + CGFloat(SupportVoicePlayer.bars - 1) * 2
  var body: some View {
    if player.failed {
      SupportBubble(outgoing: outgoing) { SupportFileButton(client: client, file: file, locale: locale) }
    } else {
      SupportBubble(outgoing: outgoing, insets: EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 12)) {
        content
      }
      .task(id: file.id) { await player.load(client: client, file: file) }
      .onDisappear { player.pause() }
    }
  }
  private var content: some View {
    let copy = SupportCopy(locale: locale)
    let ready = player.heights != nil
    let progress = player.duration > 0 ? player.position / player.duration : 0
    return HStack(spacing: 10) {
      Button { player.toggle() } label: {
        SupportIconView(player.playing ? .pause : .play, size: 14, stroke: 1, filled: true)
          .foregroundStyle(palette.bg)
          .frame(width: 32, height: 32)
          .background(palette.fg, in: Circle())
      }
      .buttonStyle(.plain)
      .disabled(!ready)
      .accessibilityLabel(player.playing ? copy(.pauseVoice) : copy(.playVoice))
      HStack(spacing: 2) {
        ForEach(0..<SupportVoicePlayer.bars, id: \.self) { index in
          RoundedRectangle(cornerRadius: 2)
            .fill(palette.fg)
            .frame(width: 3, height: player.heights?[index] ?? 4)
            .opacity(
              player.started && Double(index) < progress * Double(SupportVoicePlayer.bars) ? 0.9 : 0.4)
        }
      }
      .frame(width: width, height: 24)
      .contentShape(Rectangle())
      .gesture(
        DragGesture(minimumDistance: 0).onChanged { value in
          player.seek(Double(value.location.x / width))
        }
      )
      .allowsHitTesting(ready)
      .accessibilityElement()
      .accessibilityLabel(copy(.voiceNote))
      .accessibilityValue(
        copy(.voiceProgress, SupportCopy.clock(player.position), SupportCopy.clock(player.duration)))
      .accessibilityAdjustableAction { direction in
        guard player.duration > 0 else { return }
        let step = 5 / player.duration
        switch direction {
        case .increment: player.seek(progress + step)
        case .decrement: player.seek(progress - step)
        @unknown default: break
        }
      }
      Text(verbatim: SupportCopy.clock(player.started ? player.position : player.duration))
        .font(.system(size: 12)).monospacedDigit()
        .foregroundStyle(palette.fg2)
        .opacity(ready ? 1 : 0)
    }
  }
}
