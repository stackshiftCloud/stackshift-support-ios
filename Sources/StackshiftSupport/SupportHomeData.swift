import Foundation

extension SupportMessengerStore {
  public func loadBranding() async {
    guard branding == nil, let value = try? await client.bootstrap() else { return }
    branding = value
    calls.enabled = value.calls.enabled
    calls.brand = value.brandName
  }
  public func loadPresence(locale: SupportLocale) async {
    await synchronizeSession()
    guard !expired else { return }
    let stamp = epoch
    async let presence = try? client.availability(locale: locale)
    async let visitor = try? client.profile()
    let (nextAvailability, nextProfile) = await (presence, visitor)
    guard await valid(stamp) else { return }
    if let nextAvailability { availability = nextAvailability }
    if let nextProfile { profile = nextProfile }
  }
  public func saveEmail(_ email: String) async -> SupportFailure? {
    let stamp = epoch
    do {
      let saved = try await client.setProfile(email: email)
      guard await valid(stamp) else { return nil }
      profile = saved
      return nil
    } catch {
      return classify(error)
    }
  }
  public func ask(_ question: String) async -> String? {
    let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty, !draft(conversationID: "new").sending else { return nil }
    let previous = draft(conversationID: "new").body
    edit(conversationID: "new", body: text)
    let created = await send(conversationID: nil, expectedGeneration: epoch)
    if created != nil, draft(conversationID: "new").body.isEmpty, previous != text {
      edit(conversationID: "new", body: previous)
    }
    return created
  }
  public func reply(_ text: String, conversationID id: String) async {
    let current = draft(conversationID: id)
    guard !current.sending, current.intent == nil,
      current.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, current.files.isEmpty
    else { return }
    edit(conversationID: id, body: text)
    _ = await send(conversationID: id, expectedGeneration: epoch)
  }
  public var activeConversation: SupportConversation? {
    conversations.first { $0.state != "resolved" && $0.state != "closed" }
  }
}

enum SupportContinueStatus: Equatable {
  case resolved, waiting, answered
  var waiting: Bool { self == .waiting }
  func text(_ copy: SupportCopy, replyMinutes: Int?) -> String {
    switch self {
    case .resolved: return copy(.resolvedChip)
    case .answered: return copy(.answeredByAI)
    case .waiting:
      return [copy(.waitingForTeam), replyMinutes.map { copy(.aboutMinutes, "\($0)") }]
        .compactMap { $0 }.joined(separator: " · ")
    }
  }
}

extension SupportConversation {
  var continueStatus: SupportContinueStatus? {
    if state == "resolved" { return .resolved }
    if aiState == "waiting_for_person" { return .waiting }
    if aiState == "answering" { return .answered }
    return nil
  }
}
