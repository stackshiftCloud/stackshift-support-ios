import XCTest

@testable import StackshiftSupport

final class SupportEventParserTests: XCTestCase {
  func testParserHandlesSplitChunksCommentsCRLFAndMultilineData() {
    var parser = SupportEventParser()
    XCTAssertEqual(parser.feed(Data(": heartbeat\n\nid: c1\r\nevent: rea".utf8)), [])
    let frames = parser.feed(Data("dy\r\ndata: {}\r\n\r\ndata:one\ndata: two\n\n\n".utf8))
    XCTAssertEqual(
      frames,
      [
        SupportEventFrame(id: "c1", event: "ready", data: "{}"),
        SupportEventFrame(id: nil, event: nil, data: "one\ntwo"),
      ])
  }

  func testControlEventsClassify() {
    func action(_ event: String) -> SupportRealtimeAction {
      SupportRealtimeAction(SupportEventFrame(id: "c", event: event, data: "{}"))
    }
    XCTAssertEqual(action("ready"), .cursor)
    XCTAssertEqual(action("watermark"), .cursor)
    XCTAssertEqual(action("reconnect"), .reconnect)
    XCTAssertEqual(action("resync_required"), .resync)
    XCTAssertEqual(action("access_revoked"), .revoked)
  }

  func testResourceEventsClassify() {
    var parser = SupportEventParser()
    let frames = parser.feed(
      Data(
        (messageEvent("c1") + messageEvent("c2", type: "message.redacted")
          + "id: c3\nevent: conversation.state_changed\ndata: {\"event_type\":\"conversation.state_changed\",\"resource_type\":\"conversation\",\"resource_id\":\"room\",\"payload\":{}}\n\n"
          + "id: c4\nevent: ticket.updated\ndata: {\"event_type\":\"ticket.updated\",\"resource_type\":\"ticket_update\",\"resource_id\":\"u\",\"payload\":{\"ticket_id\":\"t\"}}\n\n"
          + "id: c5\nevent: message.created\ndata: {\"resource_type\":\"message\",\"payload\":{}}\n\n"
          + "id: c6\nevent: other\ndata: not-json\n\n"
          + "id: c7\nevent: case.updated\ndata: {\"event_type\":\"case.updated\",\"resource_type\":\"case\",\"resource_id\":\"case-1\",\"payload\":{\"conversation_id\":\"room\"}}\n\n"
          + "id: c8\nevent: case.updated\ndata: {\"event_type\":\"case.updated\",\"resource_type\":\"case\",\"resource_id\":\"case-1\",\"payload\":{}}\n\n").utf8))
    XCTAssertEqual(
      frames.map(SupportRealtimeAction.init),
      [
        .messages(conversationID: conversationID, redacted: false),
        .messages(conversationID: conversationID, redacted: true),
        .conversation("room"), .tickets, .cursor, .cursor, .caseUpdated(conversationID: "room"),
        .cursor,
      ])
    XCTAssertEqual(frames.map(\.id), ["c1", "c2", "c3", "c4", "c5", "c6", "c7", "c8"])
  }
}
