import XCTest

@testable import StackshiftSupport

final class SupportSystemEventTests: XCTestCase {
  func testSystemEventDecodesAndStaysOptional() throws {
    let joined = try JSONDecoder().decode(SupportMessage.self, from: Data("""
      {"id":"m1","conversation_id":"c1","sequence":4,"kind":"public","author_type":"system",
       "body":"Ada joined the conversation","system_event":"agent_joined","created_at":"2026-10-12T09:00:00Z"}
      """.utf8))
    XCTAssertEqual(joined.systemEvent, "agent_joined")
    let plain = try JSONDecoder().decode(SupportMessage.self, from: Data("""
      {"id":"m2","conversation_id":"c1","sequence":5,"kind":"public","author_type":"staff",
       "body":"Hello","created_at":"2026-10-12T09:01:00Z"}
      """.utf8))
    XCTAssertNil(plain.systemEvent)
  }
}
