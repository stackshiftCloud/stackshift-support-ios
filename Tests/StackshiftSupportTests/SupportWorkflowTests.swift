import XCTest

@testable import StackshiftSupport

private actor AttachmentFixture {
  var statuses = 0
  var checksum: String?
  var storageAuthorization: String?
  var uploaded = Data()
  func handle(_ request: URLRequest) -> (Int, Data) {
    let path = request.url!.path
    if request.url!.host == "storage.example.test" {
      storageAuthorization = request.value(forHTTPHeaderField: "Authorization")
      uploaded = requestBody(request)
      return (200, Data())
    }
    if path.hasSuffix("/attachments") {
      let body = try? JSONSerialization.jsonObject(with: requestBody(request)) as? [String: Any]
      checksum = body?["sha256"] as? String
      return (
        201,
        json(
          #"{"id":"file","state":"reserved","expires_at":"later","upload":{"url":"https://storage.example.test/object","method":"PUT","headers":{"Content-Type":["text/plain"]}}}"#
        )
      )
    }
    if path.hasSuffix("/complete") { return (202, json(#"{"state":"scanning_or_ready"}"#)) }
    if path.hasSuffix("/status") {
      statuses += 1
      return (
        200,
        json(
          "{\"id\":\"file\",\"filename\":\"a.txt\",\"byte_size\":3,\"declared_content_type\":\"text/plain\",\"state\":\"\(statuses == 1 ? "scanning" : "ready")\"}"
        )
      )
    }
    return (200, Data("abc".utf8))
  }
}
@MainActor final class SupportWorkflowTests: XCTestCase {
  func testCompleteAttachmentFlowWaitsForReadyAndDownloadsAuthenticated() async throws {
    let fixture = AttachmentFixture()
    await MockURLProtocol.http.reset { await fixture.handle($0) }
    let client = testClient()
    await client.restore(SupportSession(accessToken: "customer-token", refreshToken: "refresh"))
    let file = try await client.attach(
      data: Data("abc".utf8), filename: "a.txt", contentType: "text/plain")
    XCTAssertEqual(file.state, "ready")
    let checksum = await fixture.checksum
    let auth = await fixture.storageAuthorization
    let bytes = await fixture.uploaded
    XCTAssertEqual(checksum, "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    XCTAssertNil(auth)
    XCTAssertEqual(bytes, Data("abc".utf8))
    let downloaded = try await client.downloadAttachment(id: file.id)
    XCTAssertEqual(downloaded, Data("abc".utf8))
    let requests = await MockURLProtocol.http.all()
    XCTAssertEqual(
      requests.last?.value(forHTTPHeaderField: "Authorization"), "Bearer customer-token")
  }
  func testRoomRefreshRetainsHistoryAndRedactionsAndReadAcknowledgesOnlyVisible() async throws {
    await MockURLProtocol.http.reset { request in
      if request.url!.path.hasSuffix("/read-position") { return (204, Data()) }
      if request.url!.path.hasSuffix("/messages") {
        let before = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems?
          .first { $0.name == "before_sequence" }?.value
        let values = before == nil ? [3, 4] : [1, 2]
        let bodies = values.map {
          $0 == 2
            ? messageJSON($0).replacingOccurrences(
              of: "\"body\":\"Hello\"", with: "\"redacted_at\":\"now\"") : messageJSON($0)
        }.joined(separator: ",")
        return (
          200,
          json(
            "{\"items\":[\(bodies)],\"previous_sequence\":\(before == nil ? "3" : "null"),\"next_sequence\":null}"
          )
        )
      }
      return (200, json("{\"id\":\"\(conversationID)\",\"state\":\"resolved\",\"unread_count\":4,\"last_activity_at\":\"2026-10-09T12:00:00Z\",\"last_message_preview\":null,\"last_message_author_type\":null}"))
    }
    let client = testClient()
    await client.restore(SupportSession(accessToken: "token", refreshToken: "refresh"))
    let store = SupportMessengerStore(client: client)
    await store.refresh(conversationID: conversationID)
    await store.refresh(conversationID: conversationID, older: true)
    XCTAssertEqual(store.rooms[conversationID]?.messages.map(\.sequence), [1, 2, 3, 4])
    await store.refresh(conversationID: conversationID, latest: true)
    XCTAssertNil(store.rooms[conversationID]?.previous)
    XCTAssertEqual(store.rooms[conversationID]?.messages.count, 4)
    XCTAssertNotNil(store.rooms[conversationID]?.messages[1].redactedAt)
    var reads = await MockURLProtocol.http.count(
      "/support/native/v1/conversations/\(conversationID)/read-position")
    XCTAssertEqual(reads, 0)
    store.setVisible(conversationID, sequence: 4)
    try await Task.sleep(for: .milliseconds(40))
    reads = await MockURLProtocol.http.count(
      "/support/native/v1/conversations/\(conversationID)/read-position")
    XCTAssertEqual(reads, 1)
    await client.restore(SupportSession(accessToken: "different-customer", refreshToken: "refresh"))
    await store.synchronizeSession()
    XCTAssertTrue(store.rooms.isEmpty)
  }
  func testCancelledRoomRefreshReleasesLoadingAndDoesNotShowWrongRoom() async throws {
    await MockURLProtocol.http.reset { _ in
      try await Task.sleep(for: .seconds(2))
      return (200, Data())
    }
    let client = testClient()
    await client.restore(SupportSession(accessToken: "token", refreshToken: "refresh"))
    let store = SupportMessengerStore(client: client)
    let load = Task { await store.refresh(conversationID: conversationID) }
    try await Task.sleep(for: .milliseconds(30))
    load.cancel()
    await load.value
    XCTAssertFalse(store.rooms[conversationID]?.loading ?? true)
    XCTAssertTrue(store.rooms[conversationID]?.messages.isEmpty ?? false)
    XCTAssertNil(store.rooms["different"])
  }
}

private actor IncomingFixture {
  var rounds = 0
  func handle(_ request: URLRequest) -> (Int, Data) {
    if request.url!.path.hasSuffix("/messages") {
      rounds += 1
      let items = (1...rounds).map { messageJSON($0) }.joined(separator: ",")
      return (200, json("{\"items\":[\(items)],\"previous_sequence\":null,\"next_sequence\":null}"))
    }
    return (200, json("{\"id\":\"\(conversationID)\",\"state\":\"open\",\"unread_count\":0,\"last_activity_at\":\"2026-10-09T12:00:00Z\",\"last_message_preview\":null,\"last_message_author_type\":null}"))
  }
}
extension SupportWorkflowTests {
  func testIncomingEventAndNotificationRefreshPreserveDraft() async throws {
    let fixture = IncomingFixture()
    await MockURLProtocol.http.reset { await fixture.handle($0) }
    let client = testClient()
    await client.restore(SupportSession(accessToken: "token", refreshToken: "refresh"))
    let store = SupportMessengerStore(client: client)
    let events = FakeEventServer()
    store.realtime.connector = events.connector
    await store.synchronizeSession()
    store.edit(conversationID: conversationID, body: "Keep this draft")
    let polling = Task { await store.poll(conversationID: conversationID) }
    try await eventually { store.connected && store.rooms[conversationID]?.messages.count == 1 }
    events.send(messageEvent("cursor-1"))
    try await eventually { store.rooms[conversationID]?.messages.count == 2 }
    polling.cancel()
    await polling.value
    XCTAssertEqual(store.rooms[conversationID]?.messages.map(\.sequence), [1, 2])
    await store.refresh(conversationID: conversationID)
    XCTAssertEqual(store.rooms[conversationID]?.messages.map(\.sequence), [1, 2, 3])
    XCTAssertEqual(store.draft(conversationID: conversationID).body, "Keep this draft")
  }
  func testOldGenerationCannotDispatchUnderReplacementIdentity() async throws {
    await MockURLProtocol.http.reset { _ in (200, Data("{}".utf8)) }
    let client = testClient()
    await client.restore(SupportSession(accessToken: "old", refreshToken: "old-refresh"))
    let stamp = await client.sessionGeneration()
    await client.restore(SupportSession(accessToken: "new", refreshToken: "new-refresh"))
    do {
      _ = try await client.send(
        conversationID: "room", body: "old draft", idempotencyKey: "key", expectedGeneration: stamp)
      XCTFail("Old generation must not send")
    } catch {}
    do {
      _ = try await client.attach(
        data: Data("old".utf8), filename: "old.txt", contentType: "text/plain",
        expectedGeneration: stamp)
      XCTFail("Old generation must not upload")
    } catch {}
    XCTAssertTrue(SupportError.http(413, "too_large").definitivelyRejected)
    let requests = await MockURLProtocol.http.requests
    XCTAssertTrue(requests.isEmpty)
  }

  func testNestedAPIErrorAndUnavailableClassification() async throws {
    await MockURLProtocol.http.reset { _ in
      (404, Data(#"{"error":{"code":"not_found","message":"private detail"}}"#.utf8))
    }
    let client = testClient()
    await client.restore(SupportSession(accessToken: "token", refreshToken: "refresh"))
    do {
      _ = try await client.conversation(id: "room")
      XCTFail("Expected rejection")
    } catch {
      XCTAssertEqual(error as? SupportError, .http(404, "not_found"))
    }
    let store = SupportMessengerStore(client: client)
    await store.refresh(conversationID: "room")
    XCTAssertEqual(store.rooms["room"]?.error, .denied)
    XCTAssertEqual(store.rooms["room"]?.available, false)
  }

}

extension SupportWorkflowTests {
  func testNewConversationTransfersNewerDraftToDestination() async throws {
    await MockURLProtocol.http.reset { request in
      if request.httpMethod == "POST", request.url!.path.hasSuffix("/conversations") {
        try await Task.sleep(for: .milliseconds(100))
        return (
          201,
          json(
            "{\"conversation\":{\"id\":\"\(conversationID)\",\"state\":\"open\",\"created_at\":\"2026-10-09T12:00:00Z\",\"last_activity_at\":\"2026-10-09T12:00:00Z\"},\"message\":\(messageJSON(1))}"
          )
        )
      }
      if request.url!.path.hasSuffix("/messages") {
        return (
          200,
          json("{\"items\":[\(messageJSON(1))],\"previous_sequence\":null,\"next_sequence\":null}")
        )
      }
      if request.url!.path.hasSuffix("/conversations") {
        return (200, json(#"{"items":[],"total_unread_count":0}"#))
      }
      return (200, json("{\"id\":\"\(conversationID)\",\"state\":\"open\",\"unread_count\":0,\"last_activity_at\":\"2026-10-09T12:00:00Z\",\"last_message_preview\":null,\"last_message_author_type\":null}"))
    }
    let client = testClient()
    await client.restore(SupportSession(accessToken: "token", refreshToken: "refresh"))
    let store = SupportMessengerStore(client: client)
    await store.synchronizeSession()
    store.edit(conversationID: "new", body: "original")
    let sending = Task { await store.send(conversationID: nil) }
    try await Task.sleep(for: .milliseconds(40))
    store.edit(conversationID: "new", body: "newer")
    let destination = await sending.value
    XCTAssertEqual(destination, conversationID)
    XCTAssertEqual(store.draft(conversationID: conversationID).body, "newer")
    XCTAssertEqual(store.draft(conversationID: "new").body, "")
  }
}
