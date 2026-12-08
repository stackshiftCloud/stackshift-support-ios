import XCTest

@testable import StackshiftSupport

@MainActor final class StackshiftSupportTests: XCTestCase {
  func testDeepLinkRouting() async {
    let client = testClient()
    XCTAssertEqual(
      client.conversationID(
        from: URL(string: "stackshift-support://conversation/\(conversationID)")!), conversationID)
    XCTAssertNil(client.conversationID(from: URL(string: "stackshift-support://conversation/a/b")!))
    XCTAssertNil(
      client.conversationID(from: URL(string: "https://conversation/\(conversationID)")!))
  }
  func testConcurrentExpiredRequestsShareRefreshAndPreservePaging() async throws {
    await MockURLProtocol.http.reset { request in
      if request.url!.path.hasSuffix("/sessions/refresh") {
        try await Task.sleep(for: .milliseconds(50))
        return (200, json(#"{"access_token":"new-access","refresh_token":"new-refresh"}"#))
      }
      if request.value(forHTTPHeaderField: "Authorization") == "Bearer old-access" {
        return (401, json(#"{"code":"expired"}"#))
      }
      return (
        200, json("{\"items\":[\(messageJSON())],\"previous_sequence\":1,\"next_sequence\":null}")
      )
    }
    let client = testClient()
    await client.restore(SupportSession(accessToken: "old-access", refreshToken: "refresh"))
    async let first = client.messagePage(conversationID: conversationID, before: 20)
    async let second = client.messagePage(conversationID: conversationID, before: 20)
    let (a, b) = try await (first, second)
    XCTAssertEqual(a.previousSequence, 1)
    XCTAssertEqual(b.items.first?.authorType, "staff")
    let calls = await MockURLProtocol.http.count("/support/native/v1/sessions/refresh")
    XCTAssertEqual(calls, 1)
    let session = await client.currentSession()
    XCTAssertEqual(session?.accessToken, "new-access")
    let requests = await MockURLProtocol.http.all()
    XCTAssertTrue(
      requests.filter { $0.url!.path.hasSuffix("messages") }.allSatisfy {
        $0.url!.query!.contains("before_sequence=20")
      })
  }
  func testRestoreAndDestroyPreventLateAuthResurrection() async throws {
    await MockURLProtocol.http.reset { _ in
      try await Task.sleep(for: .milliseconds(200))
      return (200, json(#"{"access_token":"stale","refresh_token":"stale"}"#))
    }
    let client = testClient()
    let starting = Task { try await client.startAnonymous() }
    try await Task.sleep(for: .milliseconds(30))
    await client.restore(
      SupportSession(accessToken: "replacement", refreshToken: "replacement-refresh"))
    _ = try? await starting.value
    var session = await client.currentSession()
    XCTAssertEqual(session?.accessToken, "replacement")
    let refreshing = Task { try await client.refresh() }
    try await Task.sleep(for: .milliseconds(30))
    await client.destroy()
    _ = try? await refreshing.value
    session = await client.currentSession()
    XCTAssertNil(session)
    do {
      _ = try await client.startAnonymous()
      XCTFail("Destroyed client restarted")
    } catch { XCTAssertEqual(error as? SupportError, .destroyed) }
  }
  func testLogoutClearsBeforeNetworkAndDoesNotClearNewIdentity() async throws {
    await MockURLProtocol.http.reset { _ in
      try await Task.sleep(for: .milliseconds(150))
      return (204, Data())
    }
    let client = testClient()
    await client.restore(SupportSession(accessToken: "old", refreshToken: "old"))
    let logout = Task { await client.logout() }
    try await Task.sleep(for: .milliseconds(30))
    let empty = await client.currentSession()
    XCTAssertNil(empty)
    await client.restore(SupportSession(accessToken: "new", refreshToken: "new"))
    await logout.value
    let current = await client.currentSession()
    XCTAssertEqual(current?.accessToken, "new")
  }
  func testRedactionAndAttachmentOnlyDecodeWithoutInventingBody() throws {
    let data = json(
      """
      {"id":"m","conversation_id":"\(conversationID)","sequence":7,"kind":"public","author_type":"staff","created_at":"now","redacted_at":"later","attachments":[]}
      """)
    let message = try JSONDecoder().decode(SupportMessage.self, from: data)
    XCTAssertNil(message.body)
    XCTAssertEqual(message.sequence, 7)
    XCTAssertEqual(message.redactedAt, "later")
  }
  func testFrozenIntentKeepsNewerTextAndRemovesConsumedFiles() throws {
    let file = try JSONDecoder().decode(
      SupportAttachment.self,
      from: json(
        #"{"id":"file","filename":"x.txt","byte_size":1,"state":"ready","declared_content_type":"text/plain"}"#
      ))
    var draft = SupportDraft()
    draft.body = "Original"
    draft.files = [file]
    let intent = try XCTUnwrap(draft.begin())
    draft.rejected(intent, definite: false)
    draft.body = "Newer"
    let retry = try XCTUnwrap(draft.begin())
    XCTAssertEqual(intent.key, retry.key)
    XCTAssertEqual(retry.body, "Original")
    draft.succeeded(retry)
    XCTAssertEqual(draft.body, "Newer")
    XCTAssertTrue(draft.files.isEmpty)
    let next = try XCTUnwrap(draft.begin())
    XCTAssertNotEqual(next.key, intent.key)
    draft.rejected(next, definite: true)
    XCTAssertNil(draft.intent)
  }
}
