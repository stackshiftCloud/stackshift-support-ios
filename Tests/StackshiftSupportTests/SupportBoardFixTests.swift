import XCTest

@testable import StackshiftSupport

@MainActor final class SupportBoardFixTests: XCTestCase {
  func testAIRepliesFromTheSystemAuthorRenderAsAIGroupsWithActions() throws {
    let items = try JSONDecoder().decode(
      [SupportMessage].self,
      from: json(
        #"[{"id":"m1","conversation_id":"c","sequence":1,"kind":"public","author_type":"contact","body":"x","created_at":"2026-12-06T10:00:00Z"},{"id":"m2","conversation_id":"c","sequence":2,"kind":"public","author_type":"system","ai_generated":true,"body":"y","created_at":"2026-12-06T10:01:00Z","ai_checks":[{"label":"Errors","detail":"214"}]},{"id":"m3","conversation_id":"c","sequence":3,"kind":"public","author_type":"system","system_event":"handover","body":"z","created_at":"2026-12-06T10:02:00Z"}]"#
      ))
    XCTAssertTrue(SupportTimeline.ai(items[1]))
    XCTAssertFalse(SupportTimeline.systemLine(items[1]))
    XCTAssertTrue(SupportTimeline.systemLine(items[2]))
    XCTAssertEqual(
      SupportMessageRow.meta(items[1], seen: false, copy: SupportCopy(locale: .en)), "AI assistant · \(SupportCopy(locale: .en).time(items[1].createdAt))")
    var room = SupportRoom()
    room.messages = Array(items.prefix(2))
    let entries = SupportTimeline.entries(room, copy: SupportCopy(locale: .en))
    XCTAssertEqual(entries.map(\.id).suffix(2), ["m2", "actions-m2"])
    if case .message(_, let position) = entries[entries.count - 2].kind {
      XCTAssertTrue(position.actions)
    } else {
      XCTFail("expected the AI reply")
    }
  }

  func testNewOptionalFieldsDecodeAndDriveTheSubline() async throws {
    let conversation = try JSONDecoder().decode(
      SupportConversation.self,
      from: json(
        #"{"id":"c","state":"open","unread_count":0,"last_activity_at":"2026-12-06T10:00:00Z","last_message_author_name":"Ada Okafor","last_message_ai_generated":false}"#
      ))
    XCTAssertEqual(conversation.lastMessageAuthorName, "Ada Okafor")
    XCTAssertEqual(conversation.lastMessageAIGenerated, false)
    let bare = try JSONDecoder().decode(
      SupportConversation.self,
      from: json(#"{"id":"c","state":"open","unread_count":0,"last_activity_at":"2026-12-06T10:00:00Z"}"#))
    XCTAssertNil(bare.lastMessageAuthorName)
    let store = SupportMessengerStore(client: testClient())
    store.availability = try JSONDecoder().decode(
      SupportAvailability.self,
      from: json(#"{"open":true,"team":{"members":[],"reply_minutes":5},"ai":{"answers_now":true}}"#))
    XCTAssertEqual(store.headerSubline(SupportCopy(locale: .en)), "Team in about 5 min")
    store.availability = try JSONDecoder().decode(
      SupportAvailability.self, from: json(#"{"open":true,"team":{"members":[],"reply_minutes":5}}"#))
    XCTAssertEqual(store.headerSubline(SupportCopy(locale: .en)), "Team in about 5 min")
    store.availability = try JSONDecoder().decode(
      SupportAvailability.self,
      from: json(#"{"open":true,"team":{"members":[],"reply_minutes":null,"reply_time_label":"Replies in about 5 min"},"ai":{"answers_now":true}}"#))
    XCTAssertEqual(store.headerSubline(SupportCopy(locale: .en)), "Replies in about 5 min")
    store.availability = try JSONDecoder().decode(
      SupportAvailability.self,
      from: json(#"{"open":true,"team":{"members":[],"reply_time_label":"Replies in about 5 min"}}"#))
    XCTAssertEqual(store.headerSubline(SupportCopy(locale: .en)), "Replies in about 5 min")
  }

  func testListTimesFollowTheBoard() {
    let copy = SupportCopy(locale: .en)
    let now = SupportCopy.date("2026-12-07T12:00:00Z")!
    XCTAssertEqual(copy.listTime("2026-12-07T11:58:00Z", now: now), "2 min")
    XCTAssertEqual(copy.listTime("2026-12-06T09:00:00Z", now: now), "Yesterday")
    XCTAssertEqual(copy.listTime("2026-11-22T09:00:00Z", now: now), "22 Nov")
    XCTAssertFalse(copy.listTime("2026-12-03T09:00:00Z", now: now).contains("Dec"))
  }

  func testContinueCardStatusLineFollowsTheConversationState() throws {
    func conversation(_ state: String, _ ai: String?) throws -> SupportConversation {
      let aiField = ai.map { "\"\($0)\"" } ?? "null"
      return try JSONDecoder().decode(
        SupportConversation.self,
        from: Data(
          #"{"id":"c","state":"\#(state)","unread_count":0,"last_activity_at":"2026-12-06T10:00:00Z","ai_state":\#(aiField)}"#
            .utf8))
    }
    let copy = SupportCopy(locale: .en)
    XCTAssertEqual(try conversation("resolved", "answering").continueStatus, .resolved)
    let waiting = try conversation("open", "waiting_for_person").continueStatus
    XCTAssertEqual(waiting?.text(copy, replyMinutes: 4), "Waiting for the team · about 4 min")
    XCTAssertEqual(waiting?.text(copy, replyMinutes: nil), "Waiting for the team")
    XCTAssertEqual(try conversation("open", "answering").continueStatus?.text(copy, replyMinutes: 4), "Answered by AI")
    XCTAssertNil(try conversation("open", nil).continueStatus)
    XCTAssertNil(try conversation("open", "person_joined").continueStatus)
  }

  func testAvatarTintIsStableForTheTrimmedName() {
    XCTAssertEqual(SupportPeople.tint("Ada").0, "#f4d3c4")
    XCTAssertEqual(SupportPeople.tint("  Ada ").1, "#8a3d1c")
    XCTAssertEqual(SupportPeople.tint("Tunde").0, "#c9e4e2")
    XCTAssertEqual(SupportPeople.tint("Ngozi").0, "#f4dcae")
  }
}
