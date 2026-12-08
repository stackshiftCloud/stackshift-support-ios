import Foundation
import SwiftUI

final class DemoTransport: URLProtocol, @unchecked Sendable {
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func startLoading() {
    let id = "00000000-0000-4000-8000-000000000010"
    let path = request.url!.path
    var payload: [String: Any] = [:]
    let conversation: [String: Any] = [
      "id": id, "state": "open", "unread_count": 2, "last_message_preview": "Delivery address update",
      "last_message_author_type": "staff",
      "last_activity_at": "2026-10-09T12:00:00Z",
    ]
    if path.hasSuffix("/messages") {
      let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems ?? []
      let end =
        query.first(where: { $0.name == "before_sequence" }).flatMap { Int($0.value ?? "") }.map {
          $0 - 1
        } ?? 140
      let start = max(1, end - 49)
      let items: [[String: Any]] = (start...end).map { index in
        var item: [String: Any] = [
          "id": "message-\(index)", "conversation_id": id, "sequence": index, "kind": "public",
          "author_type": index % 2 == 0 ? "staff" : "contact", "created_at": "2026-10-09T12:00:00Z",
          "attachments": [],
        ]
        item["body"] =
          index % 2 == 0
          ? "Nous avons mis à jour votre adresse de livraison. Vous recevrez une confirmation dès que le colis sera prêt."
          : "Merci, je souhaite modifier mon adresse avant l’expédition de la commande."
        if index == 137 {
          item.removeValue(forKey: "body")
          item["redacted_at"] = "2026-10-09T12:01:00Z"
        }
        if index == 138 { item["ai_generated"] = true }
        return item
      }
      payload = [
        "items": items, "previous_sequence": start > 1 ? start as Any : NSNull(),
        "next_sequence": NSNull(),
      ]
    } else if path.hasSuffix("/conversations") {
      payload = ["items": [conversation], "next_cursor": NSNull(), "total_unread_count": 2]
    } else {
      payload = conversation
    }
    let data = try! JSONSerialization.data(withJSONObject: payload)
    client?.urlProtocol(
      self,
      didReceive: HTTPURLResponse(
        url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
      cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: data)
    client?.urlProtocolDidFinishLoading(self)
  }
  override func stopLoading() {}
}
@main struct SupportDemoApp: App {
  let client: StackshiftSupportClient
  @State var ready = false
  init() {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [DemoTransport.self]
    client = StackshiftSupportClient(
      apiOrigin: URL(string: "https://fixture.example.test")!, publishableKey: "synthetic",
      transport: URLSession(configuration: configuration))
  }
  var body: some Scene {
    WindowGroup {
      Group {
        if ready {
          if CommandLine.arguments.contains("--thread") {
            NavigationStack {
              SupportConversationView(
                client: client, conversationID: "00000000-0000-4000-8000-000000000010", locale: .fr)
            }
          } else {
            SupportMessengerView(client: client, locale: .fr)
          }
        } else {
          ProgressView()
        }
      }
      .preferredColorScheme(CommandLine.arguments.contains("--dark") ? .dark : .light)
      .task {
        await client.restore(SupportSession(accessToken: "synthetic", refreshToken: "synthetic"))
        ready = true
      }
    }
  }
}
