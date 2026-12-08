import SwiftUI

enum SupportTimeline {
  struct Position: Equatable {
    var first = true
    var last = true
    var actions = false
  }
  enum Kind {
    case day(String)
    case handover(SupportHandover)
    case identity
    case message(SupportMessage, Position)
    case actions(SupportMessage)
  }
  struct Entry: Identifiable {
    let id: String
    let kind: Kind
  }
  static func entries(_ room: SupportRoom, copy: SupportCopy, now: Date = Date()) -> [Entry] {
    let messages = room.messages
    let handover = room.detail?.handover
    let handoverDate = handover.flatMap { SupportCopy.date($0.handedOverAt) }
    let aiState = room.detail?.aiState
    let identity =
      handover != nil || aiState == "waiting_for_person" || aiState == "person_joined"
      || messages.contains { $0.authorType == "staff" && $0.aiGenerated != true }
    var result: [Entry] = []
    var placedHandover = false
    var placedIdentity = false
    func placeHandover() {
      guard let handover, !placedHandover else { return }
      placedHandover = true
      result.append(Entry(id: "handover", kind: .handover(handover)))
      if identity {
        placedIdentity = true
        result.append(Entry(id: "identity", kind: .identity))
      }
    }
    let calendar = Calendar.current
    for (index, message) in messages.enumerated() {
      let date = SupportCopy.date(message.createdAt)
      let previous = index > 0 ? messages[index - 1] : nil
      let next = index + 1 < messages.count ? messages[index + 1] : nil
      if let date {
        let previousDate = previous.flatMap { SupportCopy.date($0.createdAt) }
        if previousDate.map({ !calendar.isDate($0, inSameDayAs: date) }) ?? true {
          result.append(Entry(id: "day-\(message.id)", kind: .day(copy.day(date, now: now))))
        }
        if let handoverDate, date > handoverDate { placeHandover() }
      }
      let position = Position(
        first: previous.map { !grouped($0, message) } ?? true,
        last: next.map { !grouped(message, $0) } ?? true)
      result.append(Entry(id: message.id, kind: .message(message, position)))
    }
    placeHandover()
    if identity && !placedIdentity { result.append(Entry(id: "identity", kind: .identity)) }
    if let last = messages.last, ai(last),
      last.redactedAt == nil, handover == nil, aiState != "waiting_for_person",
      aiState != "person_joined", room.state != "resolved", room.state != "closed",
      room.draft.intent == nil, room.draft.files.isEmpty,
      room.draft.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    {
      if let index = result.lastIndex(where: { $0.id == last.id }),
        case .message(let message, var position) = result[index].kind
      {
        position.actions = true
        result[index] = Entry(id: message.id, kind: .message(message, position))
      }
      result.append(Entry(id: "actions-\(last.id)", kind: .actions(last)))
    }
    return result
  }
  static func ai(_ message: SupportMessage) -> Bool {
    message.aiGenerated == true && message.systemEvent == nil
  }
  static func systemLine(_ message: SupportMessage) -> Bool {
    message.authorType == "system" && !ai(message)
  }
  static func grouped(_ first: SupportMessage, _ second: SupportMessage) -> Bool {
    guard first.authorType == second.authorType, !systemLine(first), !systemLine(second),
      (first.aiGenerated == true) == (second.aiGenerated == true), first.authorID == second.authorID,
      let start = SupportCopy.date(first.createdAt), let end = SupportCopy.date(second.createdAt)
    else { return false }
    return end.timeIntervalSince(start) <= 300 && Calendar.current.isDate(start, inSameDayAs: end)
  }
}

@available(iOS 16.0, macOS 13.0, *)
@MainActor enum SupportThreadSlots {
  @ViewBuilder static func header(
    _ store: SupportMessengerStore, _ conversationID: String?, _ locale: SupportLocale
  ) -> some View {
    SupportCallHeaderButton(calls: store.calls, conversationID: conversationID, locale: locale)
  }
  @ViewBuilder static func strip(
    _ store: SupportMessengerStore, _ conversationID: String?, _ locale: SupportLocale
  ) -> some View {
    SupportCallStrip(
      calls: store.calls, conversationID: conversationID, brand: brand(store, locale), locale: locale)
  }
  static func brand(_ store: SupportMessengerStore, _ locale: SupportLocale) -> String {
    store.branding?.brandName ?? SupportCopy(locale: locale)(.support)
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportMessageRow: View {
  @ObservedObject var store: SupportMessengerStore
  @Environment(\.supportPalette) private var palette
  let message: SupportMessage
  let position: SupportTimeline.Position
  let seen: Bool
  let locale: SupportLocale
  let width: CGFloat
  var body: some View {
    let copy = SupportCopy(locale: locale)
    let outgoing = message.authorType == "contact"
    let text = message.redactedAt != nil ? copy(.removed) : message.body ?? ""
    let files = message.redactedAt == nil ? message.attachments ?? [] : []
    if SupportTimeline.systemLine(message) && files.isEmpty {
      Text(text)
        .font(SupportFont.label).foregroundStyle(palette.muted)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, SupportStyle.compact)
    } else {
      VStack(alignment: outgoing ? .trailing : .leading, spacing: 4) {
        if !outgoing, message.redactedAt == nil, let checks = message.aiChecks, !checks.isEmpty {
          SupportChecksCard(checks: checks, locale: locale).padding(.leading, 36)
        }
        HStack(alignment: .bottom, spacing: 8) {
          if !outgoing {
            if position.last && !position.actions {
              SupportAvatar(
                client: store.client, logo: store.branding?.messenger.logoReference, brand: store.branding?.brandName, size: 28,
                sparkle: SupportTimeline.ai(message))
            } else {
              Color.clear.frame(width: 28, height: 1)
            }
          }
          let voice = files.filter { $0.declaredContentType.hasPrefix("audio/") }
          let others = files.filter { !$0.declaredContentType.hasPrefix("audio/") }
          VStack(alignment: outgoing ? .trailing : .leading, spacing: 4) {
            if !text.isEmpty || !others.isEmpty || voice.isEmpty {
              SupportBubble(outgoing: outgoing) {
                if !text.isEmpty {
                  Text(text).textSelection(.enabled).supportLine(16, 21, .body)
                }
                ForEach(others) { file in
                  SupportFileButton(client: store.client, file: file, locale: locale)
                }
              }
            }
            ForEach(voice) { file in
              SupportVoiceNote(client: store.client, file: file, outgoing: outgoing, locale: locale)
            }
          }
        }
        if position.last && !position.actions {
          Text(Self.meta(message, seen: seen, copy: copy))
            .font(SupportFont.meta).foregroundStyle(palette.muted)
            .supportLine(12, 16, .caption1)
            .padding(outgoing ? .trailing : .leading, outgoing ? 4 : 36)
        }
      }
      .frame(maxWidth: .infinity, alignment: outgoing ? .trailing : .leading)
      .padding(outgoing ? .leading : .trailing, outgoing ? width * 0.2 : max(0, width - 36) * 0.14)
      .padding(.top, position.first ? 8 : 0)
    }
  }
  static func meta(_ message: SupportMessage, seen: Bool, copy: SupportCopy) -> String {
    let time = copy.time(message.createdAt)
    if message.authorType == "contact" { return seen ? "\(time) · \(copy(.seen))" : time }
    let author =
      SupportTimeline.ai(message)
      ? copy(.ai) : SupportTimeline.systemLine(message) ? copy(.system) : copy(.team)
    return "\(author) · \(time)"
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportChecksCard: View {
  @Environment(\.supportPalette) private var palette
  let checks: [SupportAICheck]
  let locale: SupportLocale
  var body: some View {
    let copy = SupportCopy(locale: locale)
    let shape = UnevenRoundedShape(topLeading: 6, topTrailing: 14, bottomLeading: 14, bottomTrailing: 14)
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 7) {
        HStack(spacing: 6) {
          SupportIconView(.sparkles, size: 15, stroke: 1.8).foregroundStyle(palette.accentText)
          Text(copy(.checkedAccount)).font(SupportFont.label.weight(.semibold)).foregroundStyle(palette.fg)
          Spacer(minLength: 8)
          Text(copy.checks(checks.count)).font(SupportFont.label).foregroundStyle(palette.muted)
        }
        .supportLine(13, 21, .footnote)
        ForEach(checks, id: \.self) { check in
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            SupportIconView(.check, size: 15, stroke: 2.4).foregroundStyle(palette.success)
            Text(check.label).font(SupportFont.label).foregroundStyle(palette.fg2)
              .fixedSize()
            Text(check.detail).font(SupportFont.label).foregroundStyle(palette.muted)
              .multilineTextAlignment(.trailing)
              .fixedSize(horizontal: false, vertical: true)
              .frame(maxWidth: .infinity, alignment: .trailing)
          }
          .supportLine(13, 18, .footnote)
          .accessibilityElement(children: .combine)
        }
      }
      .padding(.vertical, 10).padding(.horizontal, 12)
    }
    .background(palette.bg, in: shape)
    .overlay(shape.stroke(palette.line, lineWidth: 1))
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportFindingsCard: View {
  @Environment(\.supportPalette) private var palette
  let checks: [SupportAICheck]
  let locale: SupportLocale
  var body: some View {
    SupportCard {
      VStack(alignment: .leading, spacing: 8) {
        HStack(spacing: 6) {
          SupportIconView(.sparkles, size: 15, stroke: 1.8).foregroundStyle(palette.accentText)
          Text(SupportCopy(locale: locale)(.sentFindings))
            .font(SupportFont.label.weight(.semibold)).foregroundStyle(palette.fg)
        }
        .supportLine(13, 21, .footnote)
        VStack(alignment: .leading, spacing: 0) {
          ForEach(checks, id: \.self) { check in
            HStack(alignment: .firstTextBaseline, spacing: 0) {
              Text(verbatim: "•").frame(width: 18)
              Text(check.label).fontWeight(.medium) + Text(verbatim: ": ") + Text(check.detail)
            }
            .font(SupportFont.label).foregroundStyle(palette.fg2)
            .supportLine(13, 19, .footnote)
          }
        }
      }
      .padding(.vertical, 12).padding(.horizontal, 14)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportIdentityCard: View {
  @ObservedObject var store: SupportMessengerStore
  @Environment(\.supportPalette) private var palette
  @AppStorage("stackshift-support.reply-email-skipped") private var skipped = false
  let locale: SupportLocale
  @State private var email = ""
  @State private var saving = false
  @State private var saved = false
  @State private var problem: String?
  var body: some View {
    let copy = SupportCopy(locale: locale)
    if saved {
      Text(copy(.emailSaved)).font(SupportFont.label).foregroundStyle(palette.muted)
        .frame(maxWidth: .infinity).padding(.vertical, 4)
    } else if let profile = store.profile, !profile.identified, profile.email == nil, !skipped {
      VStack(alignment: .leading, spacing: 10) {
        VStack(alignment: .leading, spacing: 0) {
          Text(copy(.replyWhere)).font(SupportFont.body.weight(.semibold)).foregroundStyle(palette.fg)
            .supportLine(16, 21, .body)
          Text(copy(.replyDetail)).font(SupportFont.label).foregroundStyle(palette.muted)
            .supportLine(13, 18, .footnote)
        }
        VStack(alignment: .leading, spacing: 4) {
          Text(copy(.email)).font(SupportFont.meta).foregroundStyle(palette.muted)
            .supportLine(12, 21, .caption1)
          TextField(
            copy(.emailPlaceholder), text: $email,
            prompt: Text(copy(.emailPlaceholder)).foregroundColor(palette.muted)
          )
            .textFieldStyle(.plain)
            .font(SupportFont.scaled(14, .footnote))
            .foregroundStyle(palette.fg)
            .supportEmailField()
            .padding(.horizontal, 12)
            .frame(minHeight: SupportStyle.control)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: SupportStyle.radius, style: .continuous))
            .overlay(
              RoundedRectangle(cornerRadius: SupportStyle.radius, style: .continuous).strokeBorder(palette.strong))
            .onSubmit(save)
        }
          if let problem {
            Text(problem).font(SupportFont.label).foregroundStyle(palette.danger)
          }
        HStack(spacing: 8) {
          SupportAccentButton(title: copy(.save), busy: saving, action: save).disabled(saving)
          SupportOutlineButton(title: copy(.notNow)) { skipped = true }.disabled(saving)
        }
      }
      .padding(14)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(palette.bg, in: RoundedRectangle(cornerRadius: SupportStyle.card, style: .continuous))
      .overlay(RoundedRectangle(cornerRadius: SupportStyle.card, style: .continuous).strokeBorder(palette.strong))
    }
  }
  private func save() {
    let copy = SupportCopy(locale: locale)
    let value = email.trimmingCharacters(in: .whitespacesAndNewlines)
    guard value.contains("@"), value.count > 2 else {
      problem = copy(.emailInvalid)
      return
    }
    saving = true
    problem = nil
    Task {
      let failure = await store.saveEmail(value)
      saving = false
      if let failure {
        problem = failure == .invalid ? copy(.emailInvalid) : copy.failure(failure)
      } else {
        saved = true
      }
    }
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportAnswerActions: View {
  @ObservedObject var store: SupportMessengerStore
  @Environment(\.supportPalette) private var palette
  let message: SupportMessage
  let locale: SupportLocale
  let send: (String) -> Void
  var body: some View {
    let copy = SupportCopy(locale: locale)
    VStack(alignment: .leading, spacing: 4) {
      HStack(alignment: .bottom, spacing: 8) {
        SupportAvatar(client: store.client, logo: store.branding?.messenger.logoReference, brand: store.branding?.brandName, size: 28)
          .padding(.bottom, 2)
        chips(copy)
      }
      Text(SupportMessageRow.meta(message, seen: false, copy: copy))
        .font(SupportFont.meta).foregroundStyle(palette.muted)
        .supportLine(12, 16, .caption1)
        .padding(.leading, 40)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
  private func chips(_ copy: SupportCopy) -> some View {
    HStack(spacing: 8) {
      ForEach([copy(.fixedIt), copy(.talkToPerson)], id: \.self) { title in
        Button {
          send(title)
        } label: {
          Text(title)
            .font(SupportFont.label.weight(.medium))
            .foregroundStyle(palette.fg)
            .padding(.horizontal, 14)
            .frame(height: 34)
            .overlay(Capsule().strokeBorder(palette.strong))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
      }
    }
    .padding(.top, 2)
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportPendingBubble: View {
  @Environment(\.supportPalette) private var palette
  let text: String
  let sending: Bool
  let failed: Bool
  let locale: SupportLocale
  let width: CGFloat
  var body: some View {
    let copy = SupportCopy(locale: locale)
    VStack(alignment: .trailing, spacing: 4) {
      SupportBubble(outgoing: true) { Text(text).textSelection(.enabled).supportLine(16, 21, .body) }
        .opacity(failed ? 0.7 : 1)
      HStack(spacing: 4) {
        SupportIconView(failed ? .clock : .send, size: 13, stroke: 1.8)
        Text(sending ? copy(.sending) : copy(.waitingToSend))
      }
      .font(SupportFont.meta).foregroundStyle(palette.muted)
      .supportLine(12, 16, .caption1)
      .padding(.trailing, 4)
      .accessibilityElement(children: .combine)
      .accessibilityLabel(failed ? copy(.failed) : copy(.sending))
    }
    .frame(maxWidth: .infinity, alignment: .trailing)
    .padding(.leading, width * 0.2)
    .padding(.top, 8)
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportDivider: View {
  @Environment(\.supportPalette) private var palette
  let text: String
  var body: some View {
    HStack(spacing: 10) {
      Rectangle().fill(palette.line).frame(height: 1)
      Text(text).font(SupportFont.meta.weight(.medium)).foregroundStyle(palette.muted)
        .fixedSize()
        .supportLine(12, 16, .caption1)
      Rectangle().fill(palette.line).frame(height: 1)
    }
    .padding(.vertical, 10)
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportStrip: View {
  @Environment(\.supportPalette) private var palette
  let icon: SupportIcon
  let text: String
  var warning = false
  var body: some View {
    HStack(spacing: 10) {
      SupportIconView(icon, size: 18, stroke: 1.8)
      Text(text)
      Spacer(minLength: 0)
    }
    .font(SupportFont.label)
    .foregroundStyle(warning ? palette.warning : palette.fg2)
    .padding(.horizontal, 16)
    .padding(.vertical, 10)
    .background(warning ? palette.warningSoft : palette.surface)
    .overlay(alignment: .top) { Rectangle().fill(palette.line).frame(height: 1) }
    .overlay(alignment: .bottom) { Rectangle().fill(palette.line).frame(height: 1) }
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportWaitingStrip: View {
  @ObservedObject var store: SupportMessengerStore
  @Environment(\.supportPalette) private var palette
  let label: String?
  let locale: SupportLocale
  var body: some View {
    let copy = SupportCopy(locale: locale)
    let members = store.availability?.team?.members ?? []
    HStack(spacing: 10) {
      if !members.isEmpty { SupportPeople(client: store.client, members: members, size: 24) }
      VStack(alignment: .leading, spacing: 0) {
        Text(label ?? copy(.personReplies))
          .font(SupportFont.label.weight(.semibold)).foregroundStyle(palette.fg)
          .supportLine(13, 18, .footnote)
        Text(copy(.aiKeepsHelping)).font(SupportFont.meta).foregroundStyle(palette.muted)
          .supportLine(12, 16, .caption1)
      }
      Spacer(minLength: 0)
      Circle().fill(palette.warning).frame(width: 8, height: 8)
        .padding(4).background(palette.warningSoft, in: Circle()).padding(-4)
        .accessibilityHidden(true)
    }
    .accessibilityElement(children: .combine)
    .padding(.horizontal, 16)
    .padding(.vertical, 10)
    .background(palette.surface)
    .overlay(alignment: .top) { Rectangle().fill(palette.line).frame(height: 1) }
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportLatestPill: View {
  @Environment(\.supportPalette) private var palette
  let text: String
  var body: some View {
    HStack(spacing: 6) {
      SupportIconView(.arrowDown, size: 16, stroke: 1.8)
      Text(text)
    }
      .font(SupportFont.label.weight(.medium))
      .foregroundStyle(palette.fg)
      .padding(.horizontal, 14)
      .frame(minHeight: 32)
      .background(palette.raised, in: Capsule())
      .overlay(Capsule().strokeBorder(palette.line))
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportComposerBackground: View {
  @Environment(\.supportPalette) private var palette
  var body: some View {
    palette.bg
      .overlay(alignment: .top) { Rectangle().fill(palette.line).frame(height: 1) }
      .ignoresSafeArea(edges: .bottom)
  }
}

@available(iOS 16.0, macOS 13.0, *)
extension View {
  @ViewBuilder func supportEmailField() -> some View {
    #if os(iOS)
      self.keyboardType(.emailAddress).textContentType(.emailAddress)
        .textInputAutocapitalization(.never).autocorrectionDisabled()
    #else
      self.autocorrectionDisabled()
    #endif
  }
}
