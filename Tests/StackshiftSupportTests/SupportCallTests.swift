import XCTest

@testable import StackshiftSupport

final class FakeCallSession: SupportCallMediaSession, @unchecked Sendable {
  let events: AsyncStream<SupportCallMediaEvent>
  let continuation: AsyncStream<SupportCallMediaEvent>.Continuation
  private let lock = NSLock()
  private var record: [String] = []
  init() { (events, continuation) = AsyncStream<SupportCallMediaEvent>.makeStream() }
  var calls: [String] { lock.withLock { record } }
  private func note(_ value: String) { lock.withLock { record.append(value) } }
  func setMuted(_ muted: Bool) { note("muted:\(muted)") }
  func setInputDevice(_ id: String) { note("device:\(id)") }
  func inputDevices() -> [SupportAudioDevice] { [SupportAudioDevice(id: "built-in", label: "iPhone microphone")] }
  func startScreenShare() async throws { note("share") }
  func stopScreenShare() { note("unshare") }
  func audioRoutes() async -> [SupportAudioRoute] { [.receiver, .speaker] }
  func setAudioRoute(_ route: SupportAudioRoute) async throws { note("route:\(route.rawValue)") }
  func syncTracks() async { note("sync") }
  func leave() async { note("leave") }
}

final class FakeCallEngine: SupportCallMediaEngine, @unchecked Sendable {
  let session = FakeCallSession()
  private let lock = NSLock()
  private var started: [(SupportMediaJoin, SupportCallMediaOptions)] = []
  var starts: [(SupportMediaJoin, SupportCallMediaOptions)] { lock.withLock { started } }
  func start(join: SupportMediaJoin, options: SupportCallMediaOptions) async throws
    -> any SupportCallMediaSession
  {
    lock.withLock { started.append((join, options)) }
    return session
  }
}

let callID = "00000000-0000-4000-8000-0000000000c1"
func callJSON(_ state: String, ended: String? = nil, extra: String = "") -> String {
  let reason = ended.map { "\"\($0)\"" } ?? "null"
  return
    #"{"id":"\#(callID)","conversation_id":"\#(conversationID)","state":"\#(state)","answered_by":"ai","participants":[{"id":"p-ai","kind":"ai","display_name":"Assistant","avatar_url":null,"joined_at":"2026-12-06T10:00:00Z","left_at":null}],"started_at":"2026-12-06T10:00:00Z","connected_at":null,"ended_at":null,"ended_reason":\#(reason),"duration_seconds":372,"recording":{"active":false,"retention_days":0},"screen_share":{"allowed":true,"active":false},"ring":null,"reconnect":{"attempt":2,"max_attempts":5},"callback_offered":false,"summary":{"status":"pending","bullets":[]},"transcript_available":true\#(extra)}"#
}
let availabilityJSON =
  #"{"enabled":true,"state":"open","answered_by":"ai","hours_label":"Monday to Friday, 9 am to 6 pm WAT","open_until_label":"Calls open until 6 pm WAT","retry_after_seconds":null,"recording":{"enabled":false,"retention_days":30},"screen_share_allowed":true,"video_allowed":false,"callback":{"asap":true,"slots":true},"ring_seconds":45}"#

@MainActor final class SupportCallTests: XCTestCase {
  private let sameInFrench: Set<String> = ["assistant", "waitMinutes"]
  private let sameInPidgin: Set<String> = [
    "you", "assistant", "liveCaptions", "endedWith", "summary", "transcript", "yes", "no", "and", "speaker",
    "waitMinutes", "waitHour", "waitHours",
  ]

  func testRateLimitWaitReadsInMinutesThenHours() {
    let copy = SupportCallCopy(locale: .en)
    XCTAssertEqual(copy.wait(minutes: 20), "20 min")
    XCTAssertEqual(copy.wait(minutes: 60), "about 1 hour")
    XCTAssertEqual(copy.wait(minutes: 1414), "about 24 hours")
  }

  func testEveryCallCopyKeyIsTranslated() {
    for key in SupportCallText.allCases {
      let name = "\(key)"
      for value in [key.text.en, key.text.fr, key.text.pcm] {
        XCTAssertFalse(value.trimmingCharacters(in: .whitespaces).isEmpty, name)
        XCTAssertFalse(value.contains("—"), name)
      }
      let slots = key.text.en.components(separatedBy: "%@").count
      XCTAssertEqual(key.text.fr.components(separatedBy: "%@").count, slots, name)
      XCTAssertEqual(key.text.pcm.components(separatedBy: "%@").count, slots, name)
      XCTAssertEqual(key.text.fr == key.text.en, sameInFrench.contains(name), name)
      XCTAssertEqual(key.text.pcm == key.text.en, sameInPidgin.contains(name), name)
    }
    XCTAssertEqual(SupportCallCopy(locale: .en)(.attempt, "2", "5"), "Attempt 2 of 5 · audio only.")
  }

  func testBootstrapCallsGateDefaultsOffAndDecodesOn() throws {
    let off = try JSONDecoder().decode(SupportBootstrap.self, from: json(#"{"brand_name":"Acme"}"#))
    XCTAssertFalse(off.calls.enabled)
    let on = try JSONDecoder().decode(
      SupportBootstrap.self, from: json(#"{"brand_name":"Acme","calls":{"enabled":true}}"#))
    XCTAssertTrue(on.calls.enabled)
  }

  func testMainStreamCallEventsBecomeCallActions() {
    let envelope = SupportEventFrame(
      id: "9", event: "call.updated",
      data: #"{"event_type":"call.updated","resource_type":"call","payload":{"id":"x"}}"#)
    guard case .call(let event, let payload) = SupportRealtimeAction(envelope) else {
      return XCTFail("expected call action")
    }
    XCTAssertEqual(event, "call.updated")
    XCTAssertEqual(String(decoding: payload, as: UTF8.self), #"{"id":"x"}"#)
    let bare = SupportEventFrame(id: nil, event: "call.transcript", data: #"{"id":"s"}"#)
    XCTAssertEqual(SupportRealtimeAction(bare), .call(event: "call.transcript", payload: json(#"{"id":"s"}"#)))
  }

  func testStartCallSendsBodyAndKeyAndDecodesDetailedErrors() async throws {
    await MockURLProtocol.http.reset { request in
      XCTAssertEqual(request.url!.path, "/support/native/v1/conversations/\(conversationID)/calls")
      XCTAssertEqual(request.value(forHTTPHeaderField: "Idempotency-Key"), "key-1")
      let body = try XCTUnwrap(JSONSerialization.jsonObject(with: requestBody(request)) as? [String: Any])
      XCTAssertEqual(body["media"] as? String, "audio")
      XCTAssertEqual(body["recording_accepted"] as? Bool, false)
      return (
        409,
        json(#"{"error":{"code":"call_active_elsewhere","message":"x","details":{"call_id":"\#(callID)"}}}"#)
      )
    }
    let client = testClient()
    await client.restore(SupportSession(accessToken: "a", refreshToken: "r"))
    do {
      _ = try await client.startCall(conversationID: conversationID, recordingAccepted: false, idempotencyKey: "key-1")
      XCTFail("expected error")
    } catch let error as SupportCallError {
      XCTAssertEqual(error.code, "call_active_elsewhere")
      XCTAssertEqual(error.callID, callID)
    }
  }

  func testControllerStartsJoinsAndFollowsTheCall() async throws {
    await MockURLProtocol.http.reset { request in
      switch (request.httpMethod!, request.url!.path) {
      case ("GET", "/support/native/v1/calls/availability"): return (200, json(availabilityJSON))
      case ("GET", "/support/native/v1/calls/active"): return (200, json(#"{"call":null}"#))
      case ("GET", "/support/native/v1/callbacks/active"): return (200, json(#"{"callback":null}"#))
      case ("POST", "/support/native/v1/conversations/\(conversationID)/calls"):
        return (201, json(callJSON("connecting")))
      case ("POST", "/support/native/v1/calls/\(callID)/join"):
        return (
          200,
          json(#"{"call":\#(callJSON("connecting")),"media":{"provider":"cloudflare","expires_at":"2026-12-06T11:00:00Z","payload":{"session":"abc"}}}"#)
        )
      case ("POST", "/support/native/v1/calls/\(callID)/end"):
        return (200, json(callJSON("ended", ended: "caller_hangup")))
      case ("POST", "/support/native/v1/calls/\(callID)/still-here"): return (204, Data())
      default: return (200, json(#"{"segments":[]}"#))
      }
    }
    let client = testClient()
    await client.restore(SupportSession(accessToken: "token-1", refreshToken: "r"))
    let engine = FakeCallEngine()
    let calls = SupportCallController(client: client)
    let events = FakeEventServer()
    calls.realtime = SupportRealtimeSettings(connector: events.connector)
    XCTAssertFalse(calls.supported)
    await calls.prepare(conversationID: conversationID)
    XCTAssertFalse(calls.buttonVisible(conversationID))

    calls.enabled = true
    client.callMedia = engine
    await calls.prepare(conversationID: conversationID)
    XCTAssertTrue(calls.buttonVisible(conversationID))
    calls.tapCall(conversationID: conversationID)
    XCTAssertEqual(calls.phase, .start)
    XCTAssertTrue(calls.presented)

    await calls.confirmStart()
    XCTAssertEqual(calls.phase, .connecting)
    XCTAssertTrue(calls.joined)
    let started = try XCTUnwrap(engine.starts.first)
    XCTAssertEqual(started.0.provider, "cloudflare")
    XCTAssertEqual(String(decoding: started.0.payload, as: UTF8.self), #"{"session":"abc"}"#)
    XCTAssertEqual(started.1.callId, callID)
    let headers = await started.1.api.headers()
    XCTAssertEqual(headers["Authorization"], "Bearer token-1")
    XCTAssertEqual(started.1.api.baseURL.absoluteString, "https://support.example.test/support/native/v1")

    try await eventually { events.connections.count == 1 }
    XCTAssertEqual(events.connections[0].url?.path, "/support/native/v1/calls/\(callID)/events")

    calls.receive("call.updated", json(callJSON("ai")))
    XCTAssertEqual(calls.phase, .ai)
    try await eventually { engine.session.calls.contains("sync") }

    events.send(
      "event: call.transcript\ndata: {\"id\":\"s1\",\"call_id\":\"\(callID)\",\"speaker\":{\"kind\":\"ai\",\"participant_id\":\"p-ai\",\"display_name\":\"Assistant\"},\"text\":\"Sorry\",\"final\":false,\"started_ms\":10,\"activity\":null}\n\n"
    )
    events.send(
      "event: call.transcript\ndata: {\"id\":\"s1\",\"call_id\":\"\(callID)\",\"speaker\":{\"kind\":\"ai\",\"participant_id\":\"p-ai\",\"display_name\":\"Assistant\"},\"text\":\"Sorry about that.\",\"final\":true,\"started_ms\":10,\"activity\":{\"label\":\"Checked shop-api deploys and logs\"}}\n\n"
    )
    try await eventually { calls.segments.first?.final == true }
    XCTAssertEqual(calls.segments.count, 1)
    XCTAssertEqual(calls.segments[0].activity?.label, "Checked shop-api deploys and logs")

    engine.session.continuation.yield(.levels(["p-ai": 0.6]))
    engine.session.continuation.yield(.connection(.reconnecting))
    try await eventually { calls.phase == .reconnecting(attempt: 2, max: 5) }
    XCTAssertTrue(calls.speaking("p-ai"))
    engine.session.continuation.yield(.connection(.connected))
    try await eventually { calls.phase == .ai }

    calls.receive("call.silence_warning", json(#"{"call_id":"\#(callID)","seconds_left":10}"#))
    XCTAssertEqual(calls.silenceSecondsLeft, 10)
    await calls.stillHere()
    XCTAssertNil(calls.silenceSecondsLeft)

    calls.minimise()
    XCTAssertTrue(calls.stripVisible)
    calls.setMuted(true)
    XCTAssertTrue(engine.session.calls.contains("muted:true"))

    await calls.hangUp()
    XCTAssertEqual(calls.phase, .ended)
    XCTAssertTrue(calls.presented)
    try await eventually { engine.session.calls.contains("leave") }
    XCTAssertFalse(calls.joined)
    calls.receive("call.summary", json(#"{"call_id":"\#(callID)","summary":{"status":"ready","bullets":["Rolled back"]}}"#))
    XCTAssertEqual(calls.currentSummary?.bullets, ["Rolled back"])
    calls.close()
    XCTAssertEqual(calls.phase, .hidden)
  }

  func testDeniedMicrophoneEndsTheCallAndShowsMicBlocked() async throws {
    await MockURLProtocol.http.reset { request in
      switch request.url!.path {
      case "/support/native/v1/calls/\(callID)":
        return (200, json(callJSON("ringing_ai")))
      case "/support/native/v1/calls/\(callID)/join":
        return (
          200,
          json(#"{"call":\#(callJSON("ringing_ai")),"media":{"provider":"cloudflare","expires_at":"x","payload":{}}}"#)
        )
      case "/support/native/v1/calls/\(callID)/end":
        return (200, json(callJSON("ended", ended: "switched_to_chat")))
      default: return (200, json(#"{"segments":[]}"#))
      }
    }
    let client = testClient()
    await client.restore(SupportSession(accessToken: "a", refreshToken: "r"))
    let engine = FakeCallEngine()
    client.callMedia = engine
    let calls = SupportCallController(client: client)
    calls.realtime = SupportRealtimeSettings(connector: FakeEventServer().connector)
    calls.enabled = true
    client.openCall(callID: callID)
    try await eventually { client.callRequests.requested == callID }
    let opened = await calls.open(callID: callID)
    XCTAssertEqual(opened, conversationID)
    XCTAssertNil(client.callRequests.requested)
    XCTAssertEqual(calls.phase, .connecting)
    engine.session.continuation.yield(.micPermission(.denied))
    try await eventually { calls.phase == .micBlocked }
    XCTAssertTrue(engine.session.calls.contains("leave"))
    let ended = await MockURLProtocol.http.all().filter { $0.url!.path.hasSuffix("/end") }
    XCTAssertEqual(ended.count, 1)
    let body = try XCTUnwrap(JSONSerialization.jsonObject(with: requestBody(ended[0])) as? [String: String])
    XCTAssertEqual(body["reason"], "switched_to_chat")
  }

  func testAudioRouteSpeakerToggleAndReconnectDetail() async throws {
    await MockURLProtocol.http.reset { request in
      switch request.url!.path {
      case "/support/native/v1/calls/\(callID)":
        return (
          200,
          json(
            callJSON("reconnecting").replacingOccurrences(
              of: #""reconnect":{"attempt":2,"max_attempts":5}"#,
              with: #""reconnect":{"attempt":1,"max_attempts":3,"deadline_at":"2026-12-06T10:05:00Z","reason":"lost"}"#))
        )
      case "/support/native/v1/calls/\(callID)/join":
        return (
          200,
          json(#"{"call":\#(callJSON("ai")),"media":{"provider":"cloudflare","expires_at":"x","payload":{}}}"#)
        )
      default: return (200, json(#"{"segments":[]}"#))
      }
    }
    let client = testClient()
    await client.restore(SupportSession(accessToken: "a", refreshToken: "r"))
    let engine = FakeCallEngine()
    client.callMedia = engine
    let calls = SupportCallController(client: client)
    calls.realtime = SupportRealtimeSettings(connector: FakeEventServer().connector)
    calls.enabled = true
    _ = await calls.open(callID: callID)
    try await eventually { calls.audioRoutes == [.receiver, .speaker] }
    XCTAssertTrue(calls.speakerAvailable)

    engine.session.continuation.yield(.audioRoute(current: .receiver, available: [.receiver, .speaker, .wired]))
    try await eventually { calls.audioRoutes.count == 3 }
    await calls.toggleSpeaker()
    XCTAssertEqual(calls.audioRoute, .speaker)
    await calls.toggleSpeaker()
    XCTAssertEqual(calls.audioRoute, .wired)
    XCTAssertEqual(engine.session.calls.filter { $0.hasPrefix("route:") }, ["route:speaker", "route:wired"])
    engine.session.continuation.yield(.audioRoute(current: .receiver, available: [.receiver]))
    try await eventually { calls.audioRoutes == [.receiver] }
    XCTAssertFalse(calls.speakerAvailable)

    let deadline = Date().addingTimeInterval(20)
    engine.session.continuation.yield(.reconnecting(deadlineAt: deadline, reason: .networkChanged, network: .cellular))
    try await eventually { calls.phase.isReconnecting }
    XCTAssertEqual(
      calls.reconnectDetail, SupportReconnectDetail(deadline: deadline, reason: .networkChanged, network: .cellular))
    engine.session.continuation.yield(.connection(.connected))
    try await eventually { calls.phase == .ai }

    await calls.refreshActive()
    XCTAssertEqual(calls.phase, .reconnecting(attempt: 1, max: 3))
    XCTAssertEqual(calls.reconnectDetail.reason, .lost)
    XCTAssertNil(calls.reconnectDetail.network)
    XCTAssertEqual(calls.reconnectDetail.deadline, SupportCopy.date("2026-12-06T10:05:00Z"))

    let reminder = try JSONDecoder().decode(
      SupportCallback.self,
      from: json(#"{"id":"cb1","conversation_id":"c","kind":"slot","state":"waiting","reminder_email":true}"#))
    XCTAssertTrue(reminder.reminderEmail)
    let plain = try JSONDecoder().decode(
      SupportCallback.self, from: json(#"{"id":"cb1","conversation_id":"c","state":"waiting"}"#))
    XCTAssertFalse(plain.reminderEmail)
  }

  func testHonestStatesFromAvailabilityAndErrors() async throws {
    await MockURLProtocol.http.reset { request in
      switch request.url!.path {
      case "/support/native/v1/calls/availability":
        return (200, json(availabilityJSON.replacingOccurrences(of: #""state":"open""#, with: #""state":"closed""#)))
      case "/support/native/v1/calls/active": return (200, json(#"{"call":null}"#))
      case "/support/native/v1/callbacks/active": return (200, json(#"{"callback":null}"#))
      case "/support/native/v1/calls/callback-slots":
        return (200, json(#"{"timezone":"WAT","slots":[{"starts_at":"2026-12-06T15:30:00+01:00","label":"3:30 pm"}],"queue_position":2}"#))
      case "/support/native/v1/conversations/\(conversationID)/callbacks":
        return (
          201,
          json(#"{"id":"cb1","conversation_id":"\#(conversationID)","kind":"slot","scheduled_for":"2026-12-06T15:30:00+01:00","queue_position":null,"state":"waiting","attempts":0}"#)
        )
      case "/support/native/v1/callbacks/cb1": return (204, Data())
      default: return (404, Data())
      }
    }
    let client = testClient()
    await client.restore(SupportSession(accessToken: "a", refreshToken: "r"))
    client.callMedia = FakeCallEngine()
    let calls = SupportCallController(client: client)
    calls.enabled = true
    await calls.prepare(conversationID: conversationID)
    calls.tapCall(conversationID: conversationID)
    XCTAssertEqual(calls.phase, .closed)
    await calls.offerCallback()
    XCTAssertEqual(calls.phase, .callbackOffer)
    XCTAssertEqual(calls.slots?.queuePosition, 2)
    await calls.book(calls.slots?.slots.first)
    XCTAssertEqual(calls.phase, .callbackBooked)
    XCTAssertEqual(calls.callback?.id, "cb1")
    await calls.cancelCallback()
    XCTAssertNil(calls.callback)
    XCTAssertFalse(calls.presented)
    XCTAssertEqual(SupportCallCopy(locale: .en).ordinal(2), "2nd")

    await calls.handle(SupportCallError(status: 429, code: "call_rate_limited", reason: nil, retryAfterSeconds: 1190, callID: nil))
    XCTAssertEqual(calls.phase, .rateLimited(minutes: 20))
    await calls.handle(SupportCallError(status: 403, code: "sign_in_required", reason: nil, retryAfterSeconds: nil, callID: nil))
    XCTAssertEqual(calls.phase, .signInRequired)
  }
}
