import XCTest

@testable import StackshiftSupportCalls

final class CallConnectionMachineTests: XCTestCase {
  func testConnectsThenRebuildsAfterGraceOnDisconnect() {
    var machine = CallConnectionMachine(window: 20, disconnectGrace: 2, startedAt: 0)
    XCTAssertEqual(machine.state, .connecting)
    XCTAssertEqual(machine.connected(), [])
    XCTAssertEqual(machine.state, .connected)
    XCTAssertEqual(machine.disconnected(at: 10), [.rebuildAfter(2)])
    XCTAssertEqual(machine.state, .reconnecting)
    XCTAssertEqual(machine.disconnected(at: 11), [])
    XCTAssertEqual(machine.graceElapsed(), [.rebuildNow])
    XCTAssertEqual(machine.connected(), [])
    XCTAssertEqual(machine.graceElapsed(), [])
  }

  func testNetworkChangeRebuildsAtOnceAndWaitsWhileOffline() {
    var machine = CallConnectionMachine(window: 20, startedAt: 0)
    _ = machine.connected()
    XCTAssertEqual(machine.networkChanged(at: 5, available: false), [])
    XCTAssertEqual(machine.state, .reconnecting)
    XCTAssertEqual(machine.iceFailed(at: 6), [])
    XCTAssertEqual(machine.networkChanged(at: 8, available: true), [.rebuildNow])
    XCTAssertEqual(machine.since, 5)
  }

  func testRebuildBackoffCapsAndGivesUpAtWindow() {
    var machine = CallConnectionMachine(window: 20, startedAt: 0)
    _ = machine.connected()
    _ = machine.iceFailed(at: 100)
    XCTAssertEqual(machine.rebuildFailed(at: 100), [.rebuildAfter(0.5)])
    XCTAssertEqual(machine.rebuildFailed(at: 101), [.rebuildAfter(1)])
    XCTAssertEqual(machine.rebuildFailed(at: 102), [.rebuildAfter(2)])
    XCTAssertEqual(machine.rebuildFailed(at: 104), [.rebuildAfter(4)])
    XCTAssertEqual(machine.rebuildFailed(at: 108), [.rebuildAfter(4)])
    XCTAssertEqual(machine.rebuildFailed(at: 118), [.rebuildAfter(2)])
    XCTAssertEqual(machine.tick(at: 119), [])
    XCTAssertEqual(machine.tick(at: 120), [.giveUp])
    XCTAssertEqual(machine.state, .failed)
    XCTAssertEqual(machine.connected(), [])
    XCTAssertEqual(machine.state, .failed)
    XCTAssertEqual(machine.networkChanged(at: 121, available: true), [])
  }

  func testInitialConnectFailsAfterWindow() {
    var machine = CallConnectionMachine(window: 20, startedAt: 0)
    XCTAssertEqual(machine.tick(at: 19.5), [])
    XCTAssertEqual(machine.tick(at: 20), [.giveUp])
    XCTAssertEqual(machine.state, .failed)
  }

  func testConnectedResetsBackoff() {
    var machine = CallConnectionMachine(window: 20, startedAt: 0)
    _ = machine.connected()
    _ = machine.iceFailed(at: 1)
    _ = machine.rebuildFailed(at: 1)
    _ = machine.rebuildFailed(at: 2)
    _ = machine.connected()
    _ = machine.iceFailed(at: 50)
    XCTAssertEqual(machine.rebuildFailed(at: 50), [.rebuildAfter(0.5)])
  }
}

final class CallPayloadTests: XCTestCase {
  func testParsesCloudflareJoinWithDefaults() throws {
    let join = try CallMediaJoin(
      json: Data(
        """
        {"provider":"cloudflare","expires_at":"2026-12-06T10:00:00Z","payload":{
          "call_id":"7D2F3C1E-9C1B-4A55-9D8E-0F7F5B7A1C11","participant_id":"p1",
          "ice_servers":[{"urls":"stun:stun.cloudflare.com:3478"},
            {"urls":["turn:turn.cloudflare.com:443?transport=tcp"],"username":"u","credential":"c"}]}}
        """.utf8))
    let payload = try MediaPayload.parse(join)
    XCTAssertEqual(payload.participantID, "p1")
    XCTAssertEqual(payload.statsIntervalSeconds, 30)
    XCTAssertEqual(payload.reconnectSeconds, 20)
    XCTAssertEqual(payload.maxAudioBitrate, 32000)
  }

  func testRejectsOtherProvidersAndBadPayloads() {
    let livekit = CallMediaJoin(provider: "livekit", expiresAt: nil, payload: Data("{}".utf8))
    XCTAssertThrowsError(try MediaPayload.parse(livekit)) {
      XCTAssertEqual($0 as? CallMediaError, .unsupportedProvider("livekit"))
    }
    let bad = CallMediaJoin(
      provider: "cloudflare", expiresAt: nil, payload: Data(#"{"call_id":"x","participant_id":"p"}"#.utf8))
    XCTAssertThrowsError(try MediaPayload.parse(bad)) {
      XCTAssertEqual($0 as? CallMediaError, .invalidJoin)
    }
    XCTAssertThrowsError(try CallMediaJoin(json: Data("[]".utf8)))
  }

  func testCallIDOverrideAndHeaderAPI() async throws {
    let join = CallMediaJoin(
      provider: "cloudflare", expiresAt: nil, payload: Data(#"{"participant_id":"p"}"#.utf8))
    XCTAssertThrowsError(try MediaPayload.parse(join))
    let payload = try MediaPayload.parse(join, callID: "7D2F3C1E-9C1B-4A55-9D8E-0F7F5B7A1C11")
    XCTAssertEqual(payload.callID, "7d2f3c1e-9c1b-4a55-9d8e-0f7f5b7a1c11")
    let api = CallsAPI(
      api: CallMediaAPI(
        baseURL: URL(string: "https://api.example/support/native/v1/")!,
        headers: ["Authorization": "Bearer t", "X-Widget": "w"]))
    let headers = await api.headers?() ?? [:]
    XCTAssertTrue(CallsAPI.authorizes(headers))
    let request = try api.request("POST", "/calls/c/media/pull", body: [:], token: "", headers: headers)
    XCTAssertEqual(request.url?.absoluteString, "https://api.example/support/native/v1/calls/c/media/pull")
    XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer t")
    XCTAssertEqual(request.value(forHTTPHeaderField: "X-Widget"), "w")
  }

  func testMediaResponsesDecode() throws {
    let session = try JSONDecoder().decode(
      MediaSessionResponse.self,
      from: Data(
        #"{"session_id":"s","expires_at":"2026-12-06T10:00:00Z","ice_servers":[{"urls":"stun:stun.cloudflare.com:3478"},{"urls":["turn:turn.cloudflare.com:443?transport=tcp"],"username":"u","credential":"c"}]}"#
          .utf8))
    XCTAssertEqual(session.sessionID, "s")
    XCTAssertEqual(session.iceServers[0].urls, ["stun:stun.cloudflare.com:3478"])
    XCTAssertEqual(session.iceServers[1].username, "u")
    let publish = try JSONDecoder().decode(
      PublishResponse.self,
      from: Data(
        #"{"answer_sdp":"v=0","published":[{"mid":"0","track_name":"t","source":"mic","session_id":"s","participant_id":"p"}]}"#
          .utf8))
    XCTAssertEqual(publish.published.first?.participantID, "p")
    let subscribe = try JSONDecoder().decode(
      SubscribeResponse.self,
      from: Data(
        #"{"offer_sdp":"v=0","requires_answer":true,"tracks":[{"mid":"1","track_name":"t","source":"mic","participant_id":"a"},{"track_name":"x","source":"mic"}]}"#
          .utf8))
    XCTAssertTrue(subscribe.requiresAnswer)
    XCTAssertEqual(subscribe.tracks.map(\.mid), ["1"])
    XCTAssertEqual(subscribe.tracks.first?.participantID, "a")
    let empty = try JSONDecoder().decode(SubscribeResponse.self, from: Data("{}".utf8))
    XCTAssertFalse(empty.requiresAnswer)
    XCTAssertNil(empty.offerSDP)
    XCTAssertEqual(empty.tracks, [])
  }
}

final class SupportCallPushTests: XCTestCase {
  let id = "7d2f3c1e-9c1b-4a55-9d8e-0f7f5b7a1c11"

  func testParsesTopLevelNestedAndStringData() {
    let values: [AnyHashable: Any] = [
      "type": "support_call", "call_id": id.uppercased(), "conversation_id": id,
      "caller_name": " Ada ", "kind": "callback",
    ]
    let expected = SupportCallPush(callID: id, conversationID: id, callerName: "Ada", kind: "callback")
    XCTAssertEqual(SupportCallPush.parse(values), expected)
    XCTAssertEqual(SupportCallPush.parse(["aps": [:], "data": values]), expected)
    let json = String(
      decoding: try! JSONSerialization.data(withJSONObject: values as! [String: Any]), as: UTF8.self)
    XCTAssertEqual(SupportCallPush.parse(["data": json]), expected)
  }

  func testRejectsOtherTypesAndBadIDs() {
    XCTAssertNil(SupportCallPush.parse(["type": "message", "call_id": id]))
    XCTAssertNil(SupportCallPush.parse(["type": "support_call", "call_id": "nope"]))
    XCTAssertNil(SupportCallPush.parse(["type": "support_call"]))
    let push = SupportCallPush.parse([
      "type": "support_call", "call_id": id, "conversation_id": "bad", "caller_name": "  ",
    ])
    XCTAssertEqual(push?.conversationID, nil)
    XCTAssertEqual(push?.callerName, nil)
    XCTAssertEqual(push?.kind, "callback")
  }

  func testDeviceBodyAndCapabilities() {
    XCTAssertFalse(SupportCallCapabilities.callKitAllowed(regionCode: "CN"))
    XCTAssertTrue(SupportCallCapabilities.callKitAllowed(regionCode: "NG"))
    XCTAssertTrue(SupportCallCapabilities.callKitAllowed(regionCode: nil))
    let voip = SupportCallCapabilities.ios(callKitAllowed: true, voipToken: "ab")
    let body = SupportCallCapabilities.deviceBody(
      appID: "app", alertToken: "cd", voipToken: "ab", capabilities: voip)
    XCTAssertEqual(body["voip_token"] as? String, "ab")
    XCTAssertEqual(body["token"] as? String, "cd")
    XCTAssertEqual((body["call_capabilities"] as? [String: Bool])?["voip_push"], true)
    let china = SupportCallCapabilities.ios(callKitAllowed: false, voipToken: "ab")
    let fallback = SupportCallCapabilities.deviceBody(
      appID: "app", alertToken: "cd", voipToken: "ab", capabilities: china)
    XCTAssertNil(fallback["voip_token"])
    XCTAssertEqual(
      fallback["call_capabilities"] as? [String: Bool],
      ["system_call_ui": false, "voip_push": false, "full_screen": false])
    XCTAssertEqual(SupportCallHex.string(Data([0x0a, 0xff])), "0aff")
  }
}

final class CallSignallingTextTests: XCTestCase {
  func testOpusTuningRewritesExistingFmtp() {
    let sdp = [
      "v=0", "m=audio 9 UDP/TLS/RTP/SAVPF 111 0", "a=rtpmap:111 opus/48000/2",
      "a=fmtp:111 minptime=10;useinbandfec=0", "a=rtpmap:0 PCMU/8000", "",
    ].joined(separator: "\r\n")
    let tuned = OpusSDP.tune(sdp, maxAverageBitrate: 24000)
    XCTAssertTrue(
      tuned.contains("a=fmtp:111 minptime=10;useinbandfec=1;usedtx=1;stereo=0;maxaveragebitrate=24000\r\n"))
    XCTAssertTrue(tuned.hasSuffix("\r\n"))
    XCTAssertEqual(OpusSDP.tune(tuned, maxAverageBitrate: 24000), tuned)
  }

  func testOpusTuningAddsMissingFmtpAndIgnoresNonOpus() {
    let sdp = "v=0\nm=audio 9 RTP 109\na=rtpmap:109 OPUS/48000/2\na=mid:0\n"
    XCTAssertEqual(
      OpusSDP.tune(sdp, maxAverageBitrate: 32000),
      "v=0\nm=audio 9 RTP 109\na=rtpmap:109 OPUS/48000/2\na=fmtp:109 useinbandfec=1;usedtx=1;stereo=0;maxaveragebitrate=32000\na=mid:0\n"
    )
    let video = "v=0\na=rtpmap:96 VP8/90000\n"
    XCTAssertEqual(OpusSDP.tune(video, maxAverageBitrate: 32000), video)
  }

  func testStatsDigestSummarisesReports() {
    let reports: [(type: String, values: [String: Any])] = [
      ("transport", ["bytesSent": NSNumber(value: 1200), "bytesReceived": NSNumber(value: 3400)]),
      ("candidate-pair", ["state": "succeeded", "nominated": NSNumber(value: true),
        "currentRoundTripTime": NSNumber(value: 0.12), "bytesSent": NSNumber(value: 9)]),
      ("candidate-pair", ["state": "failed", "nominated": NSNumber(value: false),
        "currentRoundTripTime": NSNumber(value: 3)]),
      ("inbound-rtp", ["kind": "audio", "mid": "1", "jitter": NSNumber(value: 0.01),
        "packetsLost": NSNumber(value: 5), "packetsReceived": NSNumber(value: 95),
        "audioLevel": NSNumber(value: 0.4)]),
      ("inbound-rtp", ["kind": "audio", "mid": "2", "jitter": NSNumber(value: 0.03),
        "packetsLost": NSNumber(value: 0), "packetsReceived": NSNumber(value: 100),
        "audioLevel": NSNumber(value: 1.7)]),
      ("inbound-rtp", ["kind": "video", "mid": "3", "packetsLost": NSNumber(value: 50)]),
      ("media-source", ["kind": "audio", "audioLevel": NSNumber(value: 0.25)]),
    ]
    let digest = CallStatsDigest.from(reports)
    XCTAssertEqual(digest.bytesSent, 1200)
    XCTAssertEqual(digest.bytesReceived, 3400)
    XCTAssertEqual(digest.rttMs!, 120, accuracy: 0.001)
    XCTAssertEqual(digest.jitterMs!, 30, accuracy: 0.001)
    XCTAssertEqual(digest.lossPct!, 2.5, accuracy: 0.001)
    XCTAssertEqual(digest.levelsByMID, ["1": 0.4, "2": 1])
    XCTAssertEqual(digest.inputLevel, 0.25)
    let body = CallStatsUpload.body(
      sessionID: "s", digest: digest, network: "cellular", audioOnly: true, final: false)
    XCTAssertEqual(body["session_id"] as? String, "s")
    XCTAssertEqual(body["bytes_sent"] as? Int64, 1200)
    XCTAssertEqual(body["network"] as? String, "cellular")
    XCTAssertEqual(body["audio_only"] as? Bool, true)
  }

  func testStatsDigestFallsBackToCandidatePairBytes() {
    let digest = CallStatsDigest.from([
      ("candidate-pair", ["state": "succeeded", "nominated": NSNumber(value: true),
        "bytesSent": NSNumber(value: 10), "bytesReceived": NSNumber(value: 20)])
    ])
    XCTAssertEqual(digest.bytesSent, 10)
    XCTAssertEqual(digest.bytesReceived, 20)
    XCTAssertNil(digest.lossPct)
    XCTAssertNil(digest.rttMs)
  }
}

final class CallHeaderStub: URLProtocol, @unchecked Sendable {
  nonisolated(unsafe) static var statuses: [Int] = []
  nonisolated(unsafe) static var seen: [String] = []
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func startLoading() {
    Self.seen.append(request.value(forHTTPHeaderField: "Authorization") ?? "")
    let status = Self.statuses.isEmpty ? 200 : Self.statuses.removeFirst()
    let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: Data("{}".utf8))
    client?.urlProtocolDidFinishLoading(self)
  }
  override func stopLoading() {}
}

actor CallHeaderCounter {
  var count = 0
  func next() -> Int {
    count += 1
    return count
  }
}

final class CallHeaderProviderTests: XCTestCase {
  func testProviderRunsBeforeEveryRequestAndAgainAfter401() async throws {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [CallHeaderStub.self]
    let counter = CallHeaderCounter()
    let api = CallsAPI(
      api: CallMediaAPI(baseURL: URL(string: "https://api.example/support/native/v1")!) {
        ["Authorization": "Bearer t\(await counter.next())"]
      }, transport: URLSession(configuration: configuration))
    CallHeaderStub.seen = []
    CallHeaderStub.statuses = [200, 401, 204]
    _ = try await api.send("POST", "/calls/c/media/session", body: [:])
    _ = try await api.send("PUT", "/calls/c/media/close", body: [:])
    XCTAssertEqual(CallHeaderStub.seen, ["Bearer t1", "Bearer t2", "Bearer t3"])
  }
}

final class CallAudioRouteTests: XCTestCase {
  func testOutputPortsMapToRoutes() {
    XCTAssertEqual(CallAudioRoutes.route(forOutput: "Receiver"), .receiver)
    XCTAssertEqual(CallAudioRoutes.route(forOutput: "Speaker"), .speaker)
    XCTAssertEqual(CallAudioRoutes.route(forOutput: "BluetoothHFP"), .bluetooth)
    XCTAssertEqual(CallAudioRoutes.route(forOutput: "BluetoothA2DPOutput"), .bluetooth)
    XCTAssertEqual(CallAudioRoutes.route(forOutput: "Headphones"), .wired)
  }

  func testAvailableRoutesFollowConnectedHardware() {
    XCTAssertEqual(
      CallAudioRoutes.available(inputs: ["MicrophoneBuiltIn"], outputs: ["Receiver"], hasReceiver: true),
      [.receiver, .speaker])
    XCTAssertEqual(
      CallAudioRoutes.available(
        inputs: ["MicrophoneBuiltIn", "BluetoothHFP"], outputs: ["BluetoothHFP"], hasReceiver: true),
      [.receiver, .speaker, .bluetooth])
    XCTAssertEqual(
      CallAudioRoutes.available(inputs: ["MicrophoneWired"], outputs: ["Headphones"], hasReceiver: true),
      [.speaker, .wired])
    XCTAssertEqual(
      CallAudioRoutes.available(inputs: ["MicrophoneBuiltIn"], outputs: ["Speaker"], hasReceiver: false),
      [.speaker])
  }
}

final class CallReconnectEventTests: XCTestCase {
  func testDeadlineIsStartPlusWindowAndNetworkIsReported() {
    let wall = Date(timeIntervalSince1970: 1000)
    XCTAssertEqual(
      CallConnectionMachine.deadline(window: 20, since: 100, now: 103, wall: wall),
      Date(timeIntervalSince1970: 1017))
    XCTAssertEqual(CallConnectionMachine.reportedNetwork("cellular"), "cellular")
    XCTAssertEqual(CallConnectionMachine.reportedNetwork("other"), "unknown")
    XCTAssertEqual(CallConnectionMachine.reportedNetwork("none"), "unknown")
  }

  func testStatsCarryNetworkChangedOnlyWhenSet() {
    let digest = CallStatsDigest()
    XCTAssertNil(
      CallStatsUpload.body(sessionID: "s", digest: digest, network: "wifi", audioOnly: true, final: false)[
        "network_changed"])
    XCTAssertEqual(
      CallStatsUpload.body(
        sessionID: "s", digest: digest, network: "wifi", audioOnly: true, final: false, networkChanged: true)[
          "network_changed"] as? Bool, true)
  }
}

final class CallNotReadyStub: URLProtocol, @unchecked Sendable {
  nonisolated(unsafe) static var replies: [(Int, [String: String], String)] = []
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func startLoading() {
    let (status, headers, body) = Self.replies.removeFirst()
    let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: Data(body.utf8))
    client?.urlProtocolDidFinishLoading(self)
  }
  override func stopLoading() {}
}

final class CallPullRetryTests: XCTestCase {
  func testNotReadyCarriesRetryAfterFromDetailsHeaderOrDefault() async {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [CallNotReadyStub.self]
    let api = CallsAPI(
      api: CallMediaAPI(baseURL: URL(string: "https://api.example/support/native/v1")!) { ["Authorization": "Bearer t"] },
      transport: URLSession(configuration: configuration))
    CallNotReadyStub.replies = [
      (503, ["Retry-After": "2"], #"{"error":{"code":"media_track_not_ready","details":{"retry_after_seconds":3}}}"#),
      (503, ["Retry-After": "2"], #"{"error":{"code":"media_track_not_ready"}}"#),
      (503, [:], #"{"error":{"code":"media_track_not_ready"}}"#),
      (503, [:], #"{"error":{"code":"media_unavailable"}}"#),
    ]
    for expected in [CallMediaError.trackNotReady(retryAfterSeconds: 3), .trackNotReady(retryAfterSeconds: 2),
      .trackNotReady(retryAfterSeconds: 1), .http(503, "media_unavailable")]
    {
      do {
        _ = try await api.send("POST", "/calls/c/media/subscribe", body: ["session_id": "s"])
        XCTFail("expected \(expected)")
      } catch {
        XCTAssertEqual(error as? CallMediaError, expected)
      }
    }
    XCTAssertEqual(CallMediaError.trackNotReady(retryAfterSeconds: 1).code, "media_track_not_ready")
  }

  func testPartialSubscribeCarriesRetryAfter() throws {
    let partial = try JSONDecoder().decode(
      SubscribeResponse.self,
      from: Data(#"{"offer_sdp":"o","requires_answer":true,"tracks":[{"mid":"1","source":"mic","participant_id":"p"}],"retry_after_seconds":1}"#.utf8))
    XCTAssertEqual(partial.retryAfterSeconds, 1)
    XCTAssertTrue(partial.requiresAnswer)
    let full = try JSONDecoder().decode(SubscribeResponse.self, from: Data(#"{"offer_sdp":"o","requires_answer":true,"tracks":[]}"#.utf8))
    XCTAssertNil(full.retryAfterSeconds)
  }

  func testRetryWaitsRetryAfterUpToTenTimes() {
    XCTAssertEqual(CallPullRetry.delay(retryAfterSeconds: 2, attempt: 0), 2)
    XCTAssertEqual(CallPullRetry.delay(retryAfterSeconds: 0, attempt: 3), 1)
    XCTAssertEqual(CallPullRetry.delay(retryAfterSeconds: 1, attempt: 9), 1)
    XCTAssertNil(CallPullRetry.delay(retryAfterSeconds: 1, attempt: 10))
    XCTAssertNil(CallPullRetry.delay(retryAfterSeconds: nil, attempt: 0))
  }
}

#if os(iOS)
  import StackshiftSupport

  final class SupportCallsAdapterTests: XCTestCase {
    func testAdapterForwardsAudioRouteEvent() {
      guard
        case .audioRoute(let current, let available) = SupportCallsMediaSessionAdapter.map(
          CallMediaEvent.audioRoute(current: .bluetooth, available: [.receiver, .speaker, .bluetooth]))
      else { return XCTFail("audio route not forwarded") }
      XCTAssertEqual(current, .bluetooth)
      XCTAssertEqual(available, [.receiver, .speaker, .bluetooth])
    }

    func testAdapterForwardsReconnectingEvent() {
      let deadline = Date(timeIntervalSince1970: 1_800_000_000)
      guard
        case .reconnecting(let deadlineAt, let reason, let network) = SupportCallsMediaSessionAdapter.map(
          CallMediaEvent.reconnecting(deadline: deadline, reason: .networkChanged, network: "cellular"))
      else { return XCTFail("reconnecting not forwarded") }
      XCTAssertEqual(deadlineAt, deadline)
      XCTAssertEqual(reason, .networkChanged)
      XCTAssertEqual(network, .cellular)
      guard
        case .reconnecting(_, let lost, let unknown) = SupportCallsMediaSessionAdapter.map(
          CallMediaEvent.reconnecting(deadline: deadline, reason: .lost, network: "satellite"))
      else { return XCTFail("reconnecting not forwarded") }
      XCTAssertEqual(lost, .lost)
      XCTAssertEqual(unknown, .unknown)
    }

    @MainActor
    func testAdapterSeedsCurrentAudioRouteAtStart() async throws {
      let join = try CallMediaJoin(
        json: Data(
          #"{"provider":"cloudflare","expires_at":"2026-12-06T10:00:00Z","payload":{"call_id":"7D2F3C1E-9C1B-4A55-9D8E-0F7F5B7A1C11","participant_id":"p1"}}"#
            .utf8))
      let session = CallMediaSession(
        api: CallsAPI(api: CallMediaAPI(baseURL: URL(string: "https://api.example/support/native/v1")!)),
        payload: try MediaPayload.parse(join), payloadData: Data("{}".utf8), options: CallMediaOptions())
      let adapter = SupportCallsMediaSessionAdapter(session: session)
      var iterator = adapter.events.makeAsyncIterator()
      var seeded: [SupportCallMediaEvent] = []
      for _ in 0..<3 { if let event = await iterator.next() { seeded.append(event) } }
      guard case .micPermission(.granted) = seeded[0], case .connection = seeded[1],
        case .audioRoute(let current, let available) = seeded[2]
      else { return XCTFail("unexpected seed \(seeded)") }
      XCTAssertEqual(current, SupportCallsMediaSessionAdapter.map(session.currentAudioRoute()))
      XCTAssertEqual(available, session.audioRoutes().map(SupportCallsMediaSessionAdapter.map))
      XCTAssertFalse(available.isEmpty)
    }

    func testBlockedSessionHasNoAudioRoutes() async {
      let session = SupportCallsMediaSessionAdapter(blocked: .denied)
      let routes = await session.audioRoutes()
      XCTAssertEqual(routes, [])
      do {
        try await session.setAudioRoute(.speaker)
        XCTFail("blocked session set a route")
      } catch {}
    }
  }
#endif
