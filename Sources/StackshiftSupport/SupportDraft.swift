import Foundation

public struct SupportSendIntent: Sendable {
  public let key: String
  public let body: String
  public let attachmentIDs: [String]
}
public struct SupportDraft: Sendable {
  public var body = ""
  public var files: [SupportAttachment] = []
  public var intent: SupportSendIntent?
  public var sending = false
  public var failed = false
  public init() {}
  mutating func begin() -> SupportSendIntent? {
    guard !sending else { return nil }
    guard
      intent != nil || !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        || !files.isEmpty
    else { return nil }
    let value =
      intent
      ?? SupportSendIntent(key: UUID().uuidString, body: body, attachmentIDs: files.map(\.id))
    intent = value
    sending = true
    failed = false
    return value
  }
  mutating func succeeded(_ sent: SupportSendIntent) {
    guard intent?.key == sent.key else { return }
    if body == sent.body { body = "" }
    files.removeAll { sent.attachmentIDs.contains($0.id) }
    intent = nil
    sending = false
    failed = false
  }
  mutating func rejected(_ sent: SupportSendIntent, definite: Bool) {
    guard intent?.key == sent.key else { return }
    if definite { intent = nil }
    sending = false
    failed = true
  }
}
struct SupportRoom {
  var messages: [SupportMessage] = []
  var previous: Int?
  var state = "open"
  var detail: SupportConversation?
  var available = false
  var loading = false
  var error: SupportFailure?
  var draft = SupportDraft()
  var uploading = false
  var readSequence = 0
  var visibleSequence: Int?
  var readPending = false
  var latestRevision = 0
  var caseStatus: SupportCaseResponse?
  var caseLoading = false
  var caseError = false
  var casePending: String?
  var caseConfirmed = false
  var caseRevision = 0
}
public enum SupportFailure: Sendable, Equatable {
  case offline, expired, denied, invalid, attachment
}
