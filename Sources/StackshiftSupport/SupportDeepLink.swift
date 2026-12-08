import Foundation

public enum SupportDeepLink {
  public static let legacyScheme = "stackshift-support"
  static func conversationID(from link: URL, scheme: String) -> String? {
    guard let candidate = link.scheme?.lowercased(),
      candidate == scheme.lowercased() || candidate == legacyScheme,
      link.host == "conversation", link.pathComponents.count == 2,
      let value = link.pathComponents.last, UUID(uuidString: value) != nil
    else { return nil }
    return value
  }
}

final class SupportNavigationIntent: @unchecked Sendable {
  private let lock = NSLock()
  private var pending: String?
  func request(_ id: String) { lock.withLock { pending = id } }
  func take() -> String? {
    lock.withLock {
      defer { pending = nil }
      return pending
    }
  }
}

extension Notification.Name {
  public static let stackshiftSupportOpenConversation = Notification.Name(
    "stackshiftSupportOpenConversation")
}

extension StackshiftSupportClient {
  public nonisolated func conversationID(from deepLink: URL) -> String? {
    SupportDeepLink.conversationID(from: deepLink, scheme: deepLinkScheme)
  }
  public nonisolated func deepLink(conversationID: String) -> URL? {
    guard UUID(uuidString: conversationID) != nil else { return nil }
    return URL(string: "\(deepLinkScheme)://conversation/\(conversationID)")
  }
  public nonisolated func conversationID(fromNotification userInfo: [AnyHashable: Any]) -> String? {
    if let value = userInfo["conversation_id"] as? String, UUID(uuidString: value) != nil {
      return value
    }
    guard let link = userInfo["deep_link"] as? String, let url = URL(string: link) else {
      return nil
    }
    return conversationID(from: url)
  }
  @discardableResult
  public nonisolated func handleNotification(_ userInfo: [AnyHashable: Any]) -> Bool {
    guard let id = conversationID(fromNotification: userInfo) else { return false }
    openConversation(id)
    return true
  }
  public nonisolated func openConversation(_ id: String) {
    guard UUID(uuidString: id) != nil else { return }
    navigation.request(id)
    NotificationCenter.default.post(name: .stackshiftSupportOpenConversation, object: self)
  }
}
