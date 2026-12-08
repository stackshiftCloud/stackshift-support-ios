import XCTest

@testable import StackshiftSupport

private func caseJSON(_ id: String = conversationID) -> String {
  """
  {"case":{"id":"case","conversation_id":"\(id)","state":"waiting_for_approval","engineering_status":"waiting_deployment","revision":2,"questions":[],"deadline_at":"2099-01-01T00:00:00Z"},"confirmations":[{"receipt_id":"receipt","revision":7,"operation":"repair","arguments":{"enabled":true,"count":3,"plan":"pro"},"expires_at":"2099-01-01T00:00:00Z"}]}
  """
}
@MainActor final class SupportCaseTests: XCTestCase {
  func testExactReceiptConfirmationHasRevisionAndNoArguments() async throws {
    await MockURLProtocol.http.reset { request in
      request.httpMethod == "GET" ? (200, json(caseJSON())) : (204, Data())
    }
    let client = testClient()
    await client.restore(SupportSession(accessToken: "token", refreshToken: "refresh"))
    let response = try await client.caseStatus(conversationID: conversationID)
    XCTAssertEqual(response.currentCase?.state, "waiting_for_approval")
    XCTAssertEqual(response.currentCase?.engineeringStatus, "waiting_deployment")
    let receipt = try XCTUnwrap(response.confirmations.first)
    XCTAssertEqual(receipt.arguments["enabled"]?.display, "true")
    try await client.confirmCaseAction(
      conversationID: conversationID, receiptID: receipt.id, revision: receipt.revision)
    let requests = await MockURLProtocol.http.all()
    let request = try XCTUnwrap(requests.last)
    XCTAssertEqual(request.value(forHTTPHeaderField: "If-Match"), "7")
    XCTAssertEqual(
      request.url?.path,
      "/support/native/v1/conversations/\(conversationID)/case/confirmations/receipt")
    XCTAssertTrue(requestBody(request).isEmpty)
  }
  func testForeignConversationProjectionIsRejected() async throws {
    await MockURLProtocol.http.reset { _ in (200, json(caseJSON("other"))) }
    let client = testClient()
    await client.restore(SupportSession(accessToken: "token", refreshToken: "refresh"))
    do {
      _ = try await client.caseStatus(conversationID: conversationID)
      XCTFail("Foreign case accepted")
    } catch { XCTAssertEqual(error as? SupportError, .invalidResponse) }
  }
  func testFailedConfirmationRequiresReloadAndLogoutClearsProjection() async throws {
    await MockURLProtocol.http.reset { request in
      request.httpMethod == "GET"
        ? (200, json(caseJSON())) : (409, json(#"{"error":{"code":"stale_revision"}}"#))
    }
    let client = testClient()
    await client.restore(SupportSession(accessToken: "token", refreshToken: "refresh"))
    let store = SupportMessengerStore(client: client)
    await store.synchronizeSession()
    store.rooms[conversationID] = SupportRoom()
    await store.refreshCase(conversationID)
    let receipt = try XCTUnwrap(store.rooms[conversationID]?.caseStatus?.confirmations.first)
    await store.confirmCase(conversationID, receipt)
    XCTAssertTrue(store.rooms[conversationID]?.caseError == true)
    await store.confirmCase(conversationID, receipt)
    let requests = await MockURLProtocol.http.all()
    XCTAssertEqual(requests.filter { $0.httpMethod == "POST" }.count, 1)
    await client.restore(SupportSession(accessToken: "new-customer", refreshToken: "new"))
    await store.synchronizeSession()
    XCTAssertTrue(store.rooms.isEmpty)
  }
}
