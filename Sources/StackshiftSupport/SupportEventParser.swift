import Foundation

public struct SupportEventFrame: Equatable, Sendable {
  public var id: String?
  public var event: String?
  public var data: String
}

public struct SupportEventParser: Sendable {
  private var buffer = Data()
  private var id: String?
  private var event: String?
  private var data: [String] = []
  private var started = false
  public init() {}
  public mutating func feed(_ chunk: Data) -> [SupportEventFrame] {
    buffer.append(chunk)
    var frames: [SupportEventFrame] = []
    while let index = buffer.firstIndex(of: 10) {
      var line = Data(buffer[buffer.startIndex..<index])
      buffer = Data(buffer[buffer.index(after: index)...])
      if line.last == 13 { line.removeLast() }
      if let frame = consume(String(decoding: line, as: UTF8.self)) { frames.append(frame) }
    }
    return frames
  }
  private mutating func consume(_ line: String) -> SupportEventFrame? {
    if line.isEmpty {
      defer {
        id = nil
        event = nil
        data = []
        started = false
      }
      return started ? SupportEventFrame(id: id, event: event, data: data.joined(separator: "\n")) : nil
    }
    if line.hasPrefix(":") { return nil }
    let parts = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
    var value = parts.count > 1 ? String(parts[1]) : ""
    if value.hasPrefix(" ") { value.removeFirst() }
    switch parts[0] {
    case "id": id = value
    case "event": event = value
    case "data": data.append(value)
    default: return nil
    }
    started = true
    return nil
  }
}

public enum SupportRealtimeAction: Equatable, Sendable {
  case cursor, reconnect, resync, revoked, tickets
  case messages(conversationID: String, redacted: Bool)
  case conversation(String)
  case caseUpdated(conversationID: String)
  case call(event: String, payload: Data)

  public init(_ frame: SupportEventFrame) {
    switch frame.event {
    case "ready", "watermark": self = .cursor
    case "reconnect": self = .reconnect
    case "resync_required": self = .resync
    case "access_revoked": self = .revoked
    default: self = Self.resource(frame.event, frame.data)
    }
  }
  static let callEvents: Set<String> = [
    "call.updated", "call.moved", "call.ended", "call.summary", "callback.updated",
    "call.transcript", "call.silence_warning",
  ]
  static func callPayload(_ name: String?, _ data: String) -> (String, Data)? {
    guard let event = try? JSONSerialization.jsonObject(with: Data(data.utf8)) as? [String: Any]
    else { return nil }
    let type = event["event_type"] as? String ?? name ?? ""
    guard callEvents.contains(type) else { return nil }
    if event["event_type"] != nil, let payload = event["payload"] as? [String: Any],
      let encoded = try? JSONSerialization.data(withJSONObject: payload)
    {
      return (type, encoded)
    }
    return (type, Data(data.utf8))
  }
  private static func resource(_ name: String?, _ data: String) -> SupportRealtimeAction {
    if let (type, payload) = callPayload(name, data) { return .call(event: type, payload: payload) }
    guard let event = try? JSONSerialization.jsonObject(with: Data(data.utf8)) as? [String: Any]
    else { return .cursor }
    let type = event["event_type"] as? String ?? ""
    let resource = event["resource_type"] as? String ?? ""
    let payload = event["payload"] as? [String: Any] ?? [:]
    if resource == "message" || type.hasPrefix("message.") {
      guard let id = payload["conversation_id"] as? String, !id.isEmpty else { return .cursor }
      return .messages(conversationID: id, redacted: type == "message.redacted")
    }
    if resource == "conversation" || type.hasPrefix("conversation.") {
      let id = resource == "conversation" ? event["resource_id"] : payload["conversation_id"]
      guard let id = id as? String, !id.isEmpty else { return .cursor }
      return .conversation(id)
    }
    if resource == "case" || type.hasPrefix("case.") {
      guard let id = payload["conversation_id"] as? String, !id.isEmpty else { return .cursor }
      return .caseUpdated(conversationID: id)
    }
    if ["ticket", "ticket_update"].contains(resource) || type.hasPrefix("ticket") {
      return .tickets
    }
    return .cursor
  }
}
