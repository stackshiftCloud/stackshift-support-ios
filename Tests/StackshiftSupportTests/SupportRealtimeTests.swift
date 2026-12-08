import XCTest

@testable import StackshiftSupport

private let conversationDetail =
  "{\"id\":\"\(conversationID)\",\"state\":\"open\",\"unread_count\":1,\"last_activity_at\":\"2026-10-09T12:00:00Z\",\"last_message_preview\":\"Hi\",\"last_message_author_type\":\"staff\"}"

private func realtimeServer(_ request: URLRequest) -> (Int, Data) {
  let path = request.url!.path
  let query = request.url!.query ?? ""
  if path.hasSuffix("/messages") {
    let items = query.contains("after_sequence=1") ? [messageJSON(2)] : [messageJSON(1)]
    return (200, json("{\"items\":[\(items.joined(separator: ","))],\"previous_sequence\":null,\"next_sequence\":null}"))
  }
  if path.hasSuffix("/case") { return (200, json(#"{"case":null,"confirmations":[]}"#)) }
  if path.hasSuffix("/conversations") {
    return (200, json("{\"items\":[\(conversationDetail)],\"next_cursor\":null,\"total_unread_count\":1}"))
  }
  if path.hasSuffix("/sessions/refresh") {
    return (200, json(#"{"access_token":"new-access","refresh_token":"new-refresh"}"#))
  }
  return (200, json(conversationDetail))
}

@MainActor final class SupportRealtimeTests: XCTestCase {
  private func liveStore(_ events: FakeEventServer) async -> SupportMessengerStore {
    await MockURLProtocol.http.reset { realtimeServer($0) }
    let client = testClient()
    await client.restore(SupportSession(accessToken: "token", refreshToken: "refresh"))
    let store = SupportMessengerStore(client: client)
    store.realtime.connector = events.connector
    store.realtime.fallbackInterval = .milliseconds(100)
    store.realtime.backoffBase = .milliseconds(600)
    store.realtime.backoffCap = .milliseconds(600)
    await store.synchronizeSession()
    return store
  }
  private func paths() async -> [String] {
    await MockURLProtocol.http.all().map { "\($0.url!.path)?\($0.url!.query ?? "")" }
  }

  func testMessageEventFetchesOnlyNewerMessagesAndListWithoutPollingWhileConnected() async throws {
    let events = FakeEventServer()
    let store = await liveStore(events)
    let list = Task { await store.poll() }
    let room = Task { await store.poll(conversationID: conversationID) }
    try await eventually {
      store.connected && store.rooms[conversationID]?.messages.count == 1
        && store.conversations.count == 1
    }
    await MockURLProtocol.http.reset { realtimeServer($0) }
    try await Task.sleep(for: .milliseconds(350))
    let idle = await paths()
    XCTAssertEqual(idle, [])
    events.send(": heartbeat\n\n")
    events.send(messageEvent("cursor-1"))
    try await eventually { store.rooms[conversationID]?.messages.map(\.sequence) == [1, 2] }
    try await eventually { await self.paths().contains { $0.hasSuffix("/conversations?limit=50") } }
    let requested = await paths()
    let messages = requested.filter { $0.contains("/messages?") }
    XCTAssertEqual(messages.count, 1)
    XCTAssertTrue(messages[0].contains("after_sequence=1"))
    XCTAssertFalse(requested.contains { $0.hasSuffix("/conversations/\(conversationID)?") })
    XCTAssertFalse(requested.contains { $0.contains("/case") })
    XCTAssertEqual(events.connections.count, 1)
    await MockURLProtocol.http.reset { realtimeServer($0) }
    events.send(caseEvent("cursor-2"))
    try await eventually { await self.paths().contains { $0.contains("/case") } }
    try await Task.sleep(for: .milliseconds(100))
    let afterCase = await paths()
    XCTAssertEqual(afterCase, ["/support/native/v1/conversations/\(conversationID)/case?"])
    list.cancel()
    room.cancel()
    await list.value
    await room.value
    XCTAssertFalse(store.connected)
  }

  func testDisconnectedFallbackPollsEveryIntervalAndStopsAfterReconnect() async throws {
    let events = FakeEventServer()
    let store = await liveStore(events)
    let room = Task { await store.poll(conversationID: conversationID) }
    try await eventually { store.connected }
    events.send("id: cursor-0\nevent: ready\ndata: {}\n\n")
    try await Task.sleep(for: .milliseconds(50))
    await MockURLProtocol.http.reset { realtimeServer($0) }
    events.close()
    try await eventually { events.connections.count == 2 }
    let fallback = await paths().filter { $0.contains("/messages?") }.count
    XCTAssertGreaterThanOrEqual(fallback, 2)
    XCTAssertEqual(events.connections[0].value(forHTTPHeaderField: "Last-Event-ID"), nil)
    XCTAssertEqual(events.connections[1].value(forHTTPHeaderField: "Last-Event-ID"), "cursor-0")
    try await eventually { store.connected }
    await MockURLProtocol.http.reset { realtimeServer($0) }
    try await Task.sleep(for: .milliseconds(350))
    let afterReconnect = await paths()
    XCTAssertEqual(afterReconnect, [])
    events.send("id: cursor-1\nevent: watermark\ndata: {}\n\n")
    events.send("event: reconnect\ndata: {}\n\n")
    try await eventually { events.connections.count == 3 }
    XCTAssertEqual(events.connections[2].value(forHTTPHeaderField: "Last-Event-ID"), "cursor-1")
    events.send("event: resync_required\ndata: {\"code\":\"resync_required\"}\n\n")
    try await eventually { events.connections.count == 4 }
    XCTAssertNil(events.connections[3].value(forHTTPHeaderField: "Last-Event-ID"))
    XCTAssertEqual(store.ticketRevision, 1)
    room.cancel()
    await room.value
  }

  func testUnauthorizedStreamRefreshesOnceAndReconnectsWithNewToken() async throws {
    let events = FakeEventServer(statuses: [401, 200])
    let store = await liveStore(events)
    let room = Task { await store.poll(conversationID: conversationID) }
    try await eventually { store.connected }
    let refreshes = await MockURLProtocol.http.count("/support/native/v1/sessions/refresh")
    XCTAssertEqual(refreshes, 1)
    XCTAssertEqual(events.connections.count, 2)
    XCTAssertEqual(
      events.connections[1].value(forHTTPHeaderField: "Authorization"), "Bearer new-access")
    room.cancel()
    await room.value
  }

  func testRevokedStreamWithRejectedRefreshClearsSessionAndStorage() async throws {
    let events = FakeEventServer()
    let storage = SupportMemorySessionStorage()
    await MockURLProtocol.http.reset { request in
      request.url!.path.hasSuffix("/sessions/refresh")
        ? (401, json(#"{"error":{"code":"refresh_replayed"}}"#)) : realtimeServer(request)
    }
    let client = testClient(storage: storage)
    storage.write(client.storageKey, storedSessionJSON())
    _ = await client.restoreStoredSession()
    let store = SupportMessengerStore(client: client)
    store.realtime.connector = events.connector
    await store.synchronizeSession()
    let room = Task { await store.poll(conversationID: conversationID) }
    try await eventually { store.connected }
    events.send("event: access_revoked\ndata: {}\n\n")
    try await eventually { store.expired }
    let session = await client.currentSession()
    XCTAssertNil(session)
    XCTAssertNil(storage.read(client.storageKey))
    room.cancel()
    await room.value
  }
}
