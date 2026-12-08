import AVFoundation
import XCTest

@testable import StackshiftSupport

private actor VoiceFixture {
  var paths: [String] = []
  var channel: String?
  var type: String?
  func handle(_ request: URLRequest) -> (Int, Data) {
    if request.url!.host == "storage.example.test" { return (200, Data()) }
    let path = request.url!.path
    paths.append(path)
    if path.hasSuffix("/audio") {
      let body = try? JSONSerialization.jsonObject(with: requestBody(request)) as? [String: Any]
      channel = body?["source_channel"] as? String
      type = body?["content_type"] as? String
      return (
        201,
        json(
          #"{"id":"voice","state":"reserved","expires_at":"later","upload":{"url":"https://storage.example.test/object","method":"PUT","headers":{"Content-Type":["audio/mp4"]}}}"#
        )
      )
    }
    if path.hasSuffix("/complete") { return (202, json(#"{"state":"scanning"}"#)) }
    return (
      200,
      json(
        #"{"id":"voice","filename":"voice-note.m4a","byte_size":3,"declared_content_type":"audio/mp4","state":"ready"}"#
      )
    )
  }
}

@MainActor final class SupportVoiceTests: XCTestCase {
  func testVoiceNotesUploadThroughTheAudioRoutes() async throws {
    let fixture = VoiceFixture()
    await MockURLProtocol.http.reset { await fixture.handle($0) }
    let client = testClient()
    await client.restore(SupportSession(accessToken: "customer-token", refreshToken: "refresh"))
    let file = try await client.attach(
      data: Data("abc".utf8), filename: "voice-note.m4a", contentType: "audio/mp4", voice: true)
    XCTAssertEqual(file.state, "ready")
    let paths = await fixture.paths
    XCTAssertEqual(
      paths,
      [
        "/support/native/v1/audio", "/support/native/v1/audio/voice/complete",
        "/support/native/v1/attachments/voice/status",
      ])
    let channel = await fixture.channel
    let type = await fixture.type
    XCTAssertEqual(channel, "ios")
    XCTAssertEqual(type, "audio/mp4")
  }

  func testWaveformHeightsComeFromTheDecodedAudio() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).wav")
    defer { try? FileManager.default.removeItem(at: url) }
    let format = AVAudioFormat(standardFormatWithSampleRate: 8_000, channels: 1)!
    let frames: AVAudioFrameCount = 8_000
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
    buffer.frameLength = frames
    for index in 0..<Int(frames) {
      buffer.floatChannelData![0][index] = Float(index) / Float(frames) * sin(Float(index) * 0.3)
    }
    do {
      let audio = try AVAudioFile(
        forWriting: url,
        settings: [
          AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 8_000, AVNumberOfChannelsKey: 1,
          AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
        ])
      try audio.write(from: buffer)
    }
    let result = try SupportVoicePlayer.levels(Data(contentsOf: url), type: "wav")
    XCTAssertEqual(result.heights.count, 22)
    XCTAssertEqual(result.duration, 1, accuracy: 0.01)
    XCTAssertEqual(result.heights.last!, 22, accuracy: 0.5)
    XCTAssertLessThan(result.heights.first!, 6)
    XCTAssertTrue(result.heights.allSatisfy { (4...22).contains($0) })
  }

  func testVoiceCopyFormatsTwoValues() {
    XCTAssertEqual(SupportCopy(locale: .en)(.voiceProgress, "0:03", "0:14"), "0:03 of 0:14")
    XCTAssertEqual(SupportCopy(locale: .fr)(.voiceProgress, "0:03", "0:14"), "0:03 sur 0:14")
    XCTAssertEqual(SupportCopy.clock(74.9), "1:14")
  }
}
