import Foundation

public enum SupportCallEndReason: String, Sendable {
  case callerHangup = "caller_hangup"
  case switchedToChat = "switched_to_chat"
}

extension StackshiftSupportClient {
  public func callAvailability(conversationID: String) async throws -> SupportCallAvailability {
    try await request(
      "GET", "/calls/availability?conversation_id=\(escape(conversationID))", detailed: true)
  }
  public func startCall(conversationID: String, recordingAccepted: Bool, idempotencyKey: String)
    async throws -> SupportCall
  {
    try await request(
      "POST", "/conversations/\(escape(conversationID))/calls",
      body: ["media": "audio", "recording_accepted": recordingAccepted],
      idempotencyKey: idempotencyKey, detailed: true)
  }
  public func activeCall() async throws -> SupportCall? {
    let envelope: SupportCallActiveEnvelope = try await request("GET", "/calls/active", detailed: true)
    return envelope.call
  }
  public func call(id: String) async throws -> SupportCall {
    try await request("GET", "/calls/\(escape(id))", detailed: true)
  }
  public func joinCall(id: String, deviceLabel: String? = nil) async throws -> SupportCallJoin {
    var body: [String: Any] = [:]
    if let deviceLabel { body["device_label"] = deviceLabel }
    let data = try await response("POST", "/calls/\(escape(id))/join", body: body, detailed: true)
    return try Self.decodeJoin(data)
  }
  public func moveCallHere(id: String) async throws -> SupportCallJoin {
    let data = try await response("POST", "/calls/\(escape(id))/move-here", body: [:], detailed: true)
    return try Self.decodeJoin(data)
  }
  public func requestPerson(callID: String) async throws -> SupportCall {
    try await request("POST", "/calls/\(escape(callID))/handover", body: [:], detailed: true)
  }
  public func stillHere(callID: String) async throws {
    let _: Empty = try await request(
      "POST", "/calls/\(escape(callID))/still-here", body: [:], detailed: true)
  }
  public func endCall(id: String, reason: SupportCallEndReason) async throws -> SupportCall {
    try await request(
      "POST", "/calls/\(escape(id))/end", body: ["reason": reason.rawValue], detailed: true)
  }
  public func declineCall(id: String) async throws {
    let _: Empty = try await request("POST", "/calls/\(escape(id))/decline", body: [:], detailed: true)
  }
  public func rateCall(id: String, helpful: Bool) async throws {
    let _: Empty = try await request(
      "POST", "/calls/\(escape(id))/rating", body: ["helpful": helpful], detailed: true)
  }
  public func callTranscript(id: String) async throws -> [SupportCallSegment] {
    let transcript: SupportCallTranscript = try await request(
      "GET", "/calls/\(escape(id))/transcript", detailed: true)
    return transcript.segments
  }
  public func callbackSlots(date: String) async throws -> SupportCallbackSlots {
    try await request("GET", "/calls/callback-slots?date=\(escape(date))", detailed: true)
  }
  public func bookCallback(
    conversationID: String, scheduledFor: String?, idempotencyKey: String
  ) async throws -> SupportCallback {
    var body: [String: Any] = ["kind": scheduledFor == nil ? "asap" : "slot"]
    if let scheduledFor { body["scheduled_for"] = scheduledFor }
    return try await request(
      "POST", "/conversations/\(escape(conversationID))/callbacks", body: body,
      idempotencyKey: idempotencyKey, detailed: true)
  }
  public func activeCallback() async throws -> SupportCallback? {
    let envelope: SupportCallbackActiveEnvelope = try await request(
      "GET", "/callbacks/active", detailed: true)
    return envelope.callback
  }
  public func cancelCallback(id: String) async throws {
    let _: Empty = try await request("DELETE", "/callbacks/\(escape(id))", detailed: true)
  }
  func callEventRequest(callID: String) -> (request: URLRequest, generation: Int, access: String)? {
    guard !destroyed, let access = session?.accessToken,
      var request = try? endpoint("GET", "/calls/\(escape(callID))/events")
    else { return nil }
    request.timeoutInterval = 90
    request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
    request.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization")
    return (request, generation, access)
  }
  func callMediaAPI() -> SupportCallMediaAPI? {
    guard session != nil, let base = URL(string: "/support/native/v1", relativeTo: origin)?.absoluteURL
    else { return nil }
    return SupportCallMediaAPI(baseURL: base) { [weak self] in await self?.mediaHeaders() ?? [:] }
  }
  func mediaHeaders() async -> [String: String] {
    if let expiry = session?.accessExpiresAt.flatMap(SupportCopy.date), expiry.timeIntervalSinceNow < 30 {
      _ = try? await refresh()
    }
    guard let access = session?.accessToken else { return [:] }
    return ["Authorization": "Bearer \(access)"]
  }
  static func decodeJoin(_ data: Data) throws -> SupportCallJoin {
    guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
      let call = object["call"], let media = object["media"] as? [String: Any],
      let provider = media["provider"] as? String
    else { throw SupportError.invalidResponse }
    let payload = media["payload"].map { try? JSONSerialization.data(withJSONObject: $0) } ?? nil
    return SupportCallJoin(
      call: try JSONDecoder().decode(
        SupportCall.self, from: JSONSerialization.data(withJSONObject: call)),
      media: SupportMediaJoin(
        provider: provider, expiresAt: media["expires_at"] as? String ?? "",
        payload: payload ?? Data("{}".utf8)))
  }
}
