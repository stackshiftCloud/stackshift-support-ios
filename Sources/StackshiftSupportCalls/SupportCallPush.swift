import Foundation

public struct SupportCallPush: Sendable, Equatable {
  public let callID: String
  public let conversationID: String?
  public let callerName: String?
  public let kind: String

  public init(callID: String, conversationID: String?, callerName: String?, kind: String) {
    self.callID = callID
    self.conversationID = conversationID
    self.callerName = callerName
    self.kind = kind
  }

  public static func parse(_ payload: [AnyHashable: Any]) -> SupportCallPush? {
    if let nested = payload["data"] as? [AnyHashable: Any], let push = read(nested) { return push }
    if let text = payload["data"] as? String, let data = text.data(using: .utf8),
      let nested = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let push = read(nested)
    {
      return push
    }
    return read(payload)
  }

  private static func read(_ values: [AnyHashable: Any]) -> SupportCallPush? {
    guard values["type"] as? String == "support_call",
      let callID = (values["call_id"] as? String)?.lowercased(), UUID(uuidString: callID) != nil
    else { return nil }
    let conversation = (values["conversation_id"] as? String).flatMap {
      UUID(uuidString: $0) != nil ? $0.lowercased() : nil
    }
    let name = (values["caller_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
    return SupportCallPush(
      callID: callID, conversationID: conversation, callerName: name?.isEmpty == false ? name : nil,
      kind: values["kind"] as? String ?? "callback")
  }
}

public struct SupportCallCapabilities: Sendable, Equatable {
  public let systemCallUI: Bool
  public let voipPush: Bool
  public let fullScreen: Bool

  public var body: [String: Any] {
    ["system_call_ui": systemCallUI, "voip_push": voipPush, "full_screen": fullScreen]
  }

  static func ios(callKitAllowed: Bool, voipToken: String?) -> SupportCallCapabilities {
    SupportCallCapabilities(
      systemCallUI: callKitAllowed, voipPush: callKitAllowed && voipToken != nil,
      fullScreen: callKitAllowed)
  }

  static func deviceBody(
    appID: String, alertToken: String, voipToken: String?, capabilities: SupportCallCapabilities
  ) -> [String: Any] {
    var body: [String: Any] = [
      "platform": "ios", "app_id": appID, "token": alertToken,
      "call_capabilities": capabilities.body,
    ]
    if let voipToken, capabilities.voipPush { body["voip_token"] = voipToken }
    return body
  }

  static func callKitAllowed(regionCode: String?) -> Bool {
    regionCode?.uppercased() != "CN"
  }
}

enum SupportCallHex {
  static func string(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }
}
