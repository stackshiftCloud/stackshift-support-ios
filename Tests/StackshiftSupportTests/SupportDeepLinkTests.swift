import XCTest

@testable import StackshiftSupport

final class SupportDeepLinkTests: XCTestCase {
  func testCustomAndLegacySchemesAreAccepted() {
    let client = testClient(scheme: "acme-help")
    XCTAssertEqual(
      client.conversationID(from: URL(string: "acme-help://conversation/\(conversationID)")!),
      conversationID)
    XCTAssertEqual(
      client.conversationID(from: URL(string: "ACME-HELP://conversation/\(conversationID)")!),
      conversationID)
    XCTAssertEqual(
      client.conversationID(
        from: URL(string: "stackshift-support://conversation/\(conversationID)")!), conversationID)
    XCTAssertNil(client.conversationID(from: URL(string: "other://conversation/\(conversationID)")!))
    XCTAssertNil(client.conversationID(from: URL(string: "acme-help://conversation/not-a-uuid")!))
    XCTAssertEqual(
      client.deepLink(conversationID: conversationID)?.absoluteString,
      "acme-help://conversation/\(conversationID)")
    XCTAssertNil(client.deepLink(conversationID: "../x"))
  }

  func testPushDataPrefersConversationIDAndFallsBackToLegacyLink() {
    let client = testClient(scheme: "acme-help")
    XCTAssertEqual(
      client.conversationID(fromNotification: [
        "conversation_id": conversationID, "deep_link": "stackshift-support://conversation/x",
      ]), conversationID)
    XCTAssertEqual(
      client.conversationID(fromNotification: [
        "deep_link": "stackshift-support://conversation/\(conversationID)"
      ]), conversationID)
    XCTAssertNil(client.conversationID(fromNotification: ["conversation_id": "nope"]))
    XCTAssertNil(client.conversationID(fromNotification: [:]))
  }

  func testHandleNotificationQueuesNavigationForMessenger() {
    let client = testClient()
    XCTAssertFalse(client.handleNotification(["conversation_id": "bad"]))
    XCTAssertNil(client.navigation.take())
    XCTAssertTrue(client.handleNotification(["conversation_id": conversationID]))
    XCTAssertEqual(client.navigation.take(), conversationID)
    XCTAssertNil(client.navigation.take())
  }
}
