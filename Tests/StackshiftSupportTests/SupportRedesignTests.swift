import XCTest

@testable import StackshiftSupport

@MainActor final class SupportRedesignTests: XCTestCase {
  func testBootstrapSendsThePublishableKeyAndReadsBranding() async throws {
    await MockURLProtocol.http.reset { request in
      XCTAssertEqual(request.url!.path, "/support/native/v1/bootstrap")
      XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
      return (
        200,
        json(
          ##"{"installation_id":"i","environment":"production","brand_name":"StackShift","show_attribution":true,"messenger":{"primary_color":"#0d9488","theme":"light","logo_asset_path":"/support/native/v1/assets/a","quick_questions":{"en":["Why was I charged twice?"],"fr":[]},"locale":"en","hide_attribution":false}}"##
        )
      )
    }
    let value = try await testClient().bootstrap()
    let sent = await MockURLProtocol.http.all()[0]
    let body = try XCTUnwrap(JSONSerialization.jsonObject(with: requestBody(sent)) as? [String: String])
    XCTAssertEqual(body, ["publishable_key": "test-key"])
    XCTAssertEqual(value.brandName, "StackShift")
    XCTAssertTrue(value.showAttribution)
    XCTAssertEqual(value.messenger.primaryColor, "#0d9488")
    XCTAssertEqual(value.messenger.logoReference, "/support/native/v1/assets/a")
    XCTAssertEqual(value.messenger.quickQuestions(for: .en), ["Why was I charged twice?"])
    XCTAssertEqual(value.messenger.quickQuestions(for: .fr), ["Why was I charged twice?"])
    XCTAssertFalse(SupportPalette.resolve(host: nil, workspace: value.messenger.theme, system: .dark))
    XCTAssertTrue(SupportPalette.resolve(host: nil, workspace: nil, system: .light))
    XCTAssertTrue(SupportPalette.resolve(host: .dark, workspace: "light", system: .light))
    XCTAssertNil(SupportPalette.forced(host: nil, workspace: "system"))
    XCTAssertFalse(SupportPalette.resolve(host: nil, workspace: "system", system: .light))
    XCTAssertTrue(SupportPalette.resolve(host: nil, workspace: "system", system: .dark))
    XCTAssertEqual(SupportPalette.forced(host: nil, workspace: "dark"), .dark)
    XCTAssertEqual(SupportPalette.forced(host: .light, workspace: "dark"), .light)
  }

  func testAvailabilityConversationAndMessagesDecodeTheNewOptionalFields() async throws {
    await MockURLProtocol.http.reset { request in
      switch request.url!.path {
      case "/support/native/v1/availability":
        XCTAssertEqual(request.url!.query, "locale=fr")
        return (
          200,
          json(
            #"{"open":true,"expected_response":"Replies in about 5 min","team":{"members":[{"display_name":"Ada","avatar_url":null}],"reply_time_label":"Replies in about 5 min"},"ai":{"answers_now":true}}"#
          )
        )
      case "/support/native/v1/conversations/\(conversationID)":
        return (
          200,
          json(
            #"{"id":"\#(conversationID)","state":"open","unread_count":0,"last_activity_at":"2026-12-06T10:05:00Z","last_message_preview":null,"last_message_author_type":null,"ai_state":"waiting_for_person","handover":{"handed_over_at":"2026-12-06T10:04:00Z","checks":[{"label":"Server status","detail":"Running"}],"expected_wait_label":"about 4 min"}}"#
          )
        )
      default:
        XCTAssertTrue(request.url!.query!.contains("locale=pcm"))
        return (
          200,
          json(
            #"{"items":[{"id":"m1","conversation_id":"\#(conversationID)","sequence":1,"kind":"public","author_type":"staff","ai_generated":true,"body":"Roll back","created_at":"2026-12-06T10:02:00Z","ai_checks":[{"label":"Errors","detail":"214 timeouts"}]}],"previous_sequence":null,"next_sequence":null}"#
          )
        )
      }
    }
    let client = testClient()
    await client.restore(SupportSession(accessToken: "access", refreshToken: "refresh"))
    let presence = try await client.availability(locale: .fr)
    XCTAssertEqual(presence.ai?.answersNow, true)
    XCTAssertEqual(presence.team?.members.map(\.displayName), ["Ada"])
    XCTAssertNil(presence.team?.members.first?.avatarURL)
    let detail = try await client.conversation(id: conversationID)
    XCTAssertEqual(detail.aiState, "waiting_for_person")
    XCTAssertEqual(detail.handover?.checks.first?.label, "Server status")
    XCTAssertEqual(detail.handover?.expectedWaitLabel, "about 4 min")
    let page = try await client.messagePage(conversationID: conversationID, locale: .pcm)
    XCTAssertEqual(page.items.first?.aiChecks, [SupportAICheck(label: "Errors", detail: "214 timeouts")])
  }

  func testNullAIStateAndHandoverDecode() throws {
    let value = try JSONDecoder().decode(
      SupportConversation.self,
      from: json(
        #"{"id":"c","state":"open","unread_count":1,"last_activity_at":"2026-12-06T10:00:00Z","last_message_preview":"Rolled back","ai_state":null,"handover":null,"title":null}"#
      ))
    XCTAssertNil(value.aiState)
    XCTAssertNil(value.handover)
    XCTAssertNil(value.title)
    XCTAssertEqual(value.displayTitle, "Rolled back")
    XCTAssertNil(value.secondaryPreview)
    let titled = try JSONDecoder().decode(
      SupportConversation.self,
      from: json(
        #"{"id":"c","state":"open","unread_count":0,"last_activity_at":"2026-12-06T10:00:00Z","last_message_preview":"Rolled back","title":"academium-prod-1 is timing out"}"#
      ))
    XCTAssertEqual(titled.displayTitle, "academium-prod-1 is timing out")
    XCTAssertEqual(titled.secondaryPreview, "Rolled back")
  }

  func testTimelineGroupsMessagesAndPlacesHandoverAndAnswerActions() throws {
    func message(_ sequence: Int, _ author: String, ai: Bool = false, at time: String) -> String {
      #"{"id":"m\#(sequence)","conversation_id":"c","sequence":\#(sequence),"kind":"public","author_type":"\#(author)","ai_generated":\#(ai),"body":"x","created_at":"2026-12-06T\#(time):00Z"}"#
    }
    let items = try JSONDecoder().decode(
      [SupportMessage].self,
      from: json(
        "[" + [
          message(1, "contact", at: "10:00"), message(2, "contact", at: "10:01"),
          message(3, "staff", ai: true, at: "10:02"),
        ].joined(separator: ",") + "]"))
    var room = SupportRoom()
    room.messages = items
    let copy = SupportCopy(locale: .en)
    let now = SupportCopy.date("2026-12-06T12:00:00Z")!
    let open = SupportTimeline.entries(room, copy: copy, now: now)
    XCTAssertEqual(open.map(\.id), ["day-m1", "m1", "m2", "m3", "actions-m3"])
    var typing = room
    typing.draft.body = "It started after the deploy"
    XCTAssertEqual(
      SupportTimeline.entries(typing, copy: copy, now: now).map(\.id), ["day-m1", "m1", "m2", "m3"])
    if case .message(_, let position) = open[1].kind {
      XCTAssertEqual(position, .init(first: true, last: false))
    } else {
      XCTFail("expected a message")
    }
    room.detail = try JSONDecoder().decode(
      SupportConversation.self,
      from: json(
        #"{"id":"c","state":"open","unread_count":0,"last_activity_at":"2026-12-06T10:05:00Z","ai_state":"waiting_for_person","handover":{"handed_over_at":"2026-12-06T10:01:30Z","checks":[],"expected_wait_label":null}}"#
      ))
    let handed = SupportTimeline.entries(room, copy: copy, now: now)
    XCTAssertEqual(handed.map(\.id), ["day-m1", "m1", "m2", "handover", "identity", "m3"])
  }

  func testOnAccentTextFollowsContrast() {
    XCTAssertEqual(SupportRGB(hex: "#7f0df2")!.luminance > 0.179, false)
    XCTAssertEqual(SupportRGB(hex: "#fbbf24")!.luminance > 0.179, true)
    XCTAssertNil(SupportRGB(hex: "purple"))
  }
}
