import XCTest

@testable import StackshiftSupport

final class SupportCopyTests: XCTestCase {
  private let sameInFrench: Set<String> = ["message", "messages", "minutesShort"]
  private let sameInPidgin: Set<String> = [
    "support", "message", "send", "team", "ai", "system", "cancel", "home", "messages", "help",
    "close", "now", "continueLabel", "quickQuestions", "searchHelp", "today",
    "yesterday", "oneCheck", "checks", "email", "emailPlaceholder", "save", "more", "openSupport",
    "poweredBy", "minutesShort", "aiPrefix", "cancelRecording", "sendVoice", "voiceNote",
  ]

  func testEveryCopyKeyIsTranslated() {
    for key in SupportCopy.Key.allCases {
      assertTranslated("\(key)", key.text)
    }
  }

  func testEveryCaseKeyIsTranslated() {
    for key in SupportCaseText.allCases {
      assertTranslated("case.\(key)", key.text)
    }
  }

  func testLocaleIdentifiersResolveWithEnglishFallback() {
    XCTAssertEqual(SupportLocale(identifier: "fr"), .fr)
    XCTAssertEqual(SupportLocale(identifier: "fr-FR"), .fr)
    XCTAssertEqual(SupportLocale(identifier: "FR_ca"), .fr)
    XCTAssertEqual(SupportLocale(identifier: "pcm-NG"), .pcm)
    XCTAssertEqual(SupportLocale(identifier: "de-DE"), .en)
    XCTAssertEqual(SupportLocale(identifier: ""), .en)
    XCTAssertEqual(SupportLocale(rawValue: "pcm"), .pcm)
  }

  func testCaseStatesFallBackAndUnknownEngineeringIsHidden() {
    let copy = SupportCaseCopy(locale: .pcm)
    XCTAssertEqual(copy.state("waiting_for_customer"), SupportCaseText.waitingForCustomer.text.pcm)
    XCTAssertEqual(copy.state("future_state"), SupportCaseText.active.text.pcm)
    XCTAssertEqual(copy.engineering("verified"), SupportCaseText.engineeringVerified.text.pcm)
    XCTAssertNil(copy.engineering("future_status"))
    XCTAssertNil(copy.engineering(nil))
  }

  private func assertTranslated(_ name: String, _ text: SupportText) {
    let bare = name.replacingOccurrences(of: "case.", with: "")
    for value in [text.en, text.fr, text.pcm] {
      XCTAssertFalse(value.trimmingCharacters(in: .whitespaces).isEmpty, name)
    }
    XCTAssertTrue(
      (text.fr != text.en) != (name == bare && sameInFrench.contains(bare)),
      "\(name) French must differ from English unless allowlisted, and allowlisted keys must stay identical")
    XCTAssertTrue(
      (text.pcm != text.en) != (name == bare && sameInPidgin.contains(bare)),
      "\(name) Pidgin must differ from English unless allowlisted, and allowlisted keys must stay identical")
  }
}
