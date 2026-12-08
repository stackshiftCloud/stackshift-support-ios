import SwiftUI

@available(iOS 16.0, macOS 13.0, *)
struct SupportHomeView: View {
  @ObservedObject var store: SupportMessengerStore
  @Environment(\.supportPalette) private var palette
  let locale: SupportLocale
  let close: (() -> Void)?
  let open: (SupportRoute) -> Void
  let search: () -> Void
  @State private var asking: String?
  @FocusState private var askFocused: Bool
  var body: some View {
    let copy = SupportCopy(locale: locale)
    let messenger = store.branding?.messenger
    ScrollView {
      VStack(spacing: 0) {
        header(copy)
        VStack(alignment: .leading, spacing: 14) {
          VStack(alignment: .leading, spacing: 4) {
            Text(greeting(copy)).font(SupportFont.greeting).foregroundStyle(palette.fg)
            Text(copy(.greetingDetail)).font(SupportFont.body).foregroundStyle(palette.muted)
              .supportLine(16, 21, .body)
          }
          presence(copy)
          askField(copy)
          if let active = store.activeConversation { continueCard(active, copy) }
          let questions = messenger?.quickQuestions(for: locale) ?? []
          if !questions.isEmpty { quickQuestions(questions, copy) }
          Button(action: search) {
            HStack(spacing: 10) {
              SupportIconView(.search, size: 18, stroke: 1.8).foregroundStyle(palette.muted)
              Text(copy(.searchHelp)).foregroundStyle(palette.muted)
              Spacer(minLength: 0)
            }
            .font(SupportFont.body)
            .padding(.horizontal, 14)
            .frame(height: 46)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(palette.line))
          }
          .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 16)
      }
    }
    .scrollDismissesKeyboard(.interactively)
    .background(palette.bg.ignoresSafeArea())
    .refreshable {
      await store.refreshConversations()
      await store.loadPresence(locale: locale)
    }
  }
  private func greeting(_ copy: SupportCopy) -> String {
    if let name = store.profile?.displayName?.split(separator: " ").first, !name.isEmpty {
      return copy(.greetingNamed, String(name))
    }
    return store.branding?.messenger.greeting(for: locale) ?? copy(.greeting)
  }
  private func header(_ copy: SupportCopy) -> some View {
    HStack(spacing: 12) {
      SupportAvatar(
        client: store.client, logo: store.branding?.messenger.logoReference, brand: store.branding?.brandName, size: 32, sparkle: false,
        radius: 9)
      Text(store.branding?.brandName ?? copy(.support))
        .font(SupportFont.title).foregroundStyle(palette.fg).lineLimit(1)
      Spacer(minLength: 0)
      if let close {
        Button(action: close) {
          SupportIconView(.close, size: 18, stroke: 1.8)
            .foregroundStyle(palette.muted)
            .frame(width: 30, height: 30)
            .background(palette.raised, in: Circle())
            .frame(width: 48, height: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(copy(.close))
      }
    }
    .padding(.leading, 16)
    .padding(.trailing, 8)
    .frame(height: 52)
  }
  @ViewBuilder private func presence(_ copy: SupportCopy) -> some View {
    let ai = store.availability?.ai?.answersNow == true
    let team = store.availability?.team
    let showTeam = team.map { !$0.members.isEmpty || $0.replyTimeLabel != nil || $0.replyMinutes != nil } ?? false
    if ai || showTeam {
      SupportCard {
        if ai {
          HStack(spacing: 12) {
            SupportAvatar(client: store.client, logo: store.branding?.messenger.logoReference, brand: store.branding?.brandName, size: 32)
            VStack(alignment: .leading, spacing: 0) {
              Text(copy(.ai)).font(SupportFont.body.weight(.semibold)).foregroundStyle(palette.fg)
                .supportLine(16, 21, .body)
              Text(copy(.aiDetail)).font(SupportFont.label).foregroundStyle(palette.muted)
                .supportLine(13, 21, .footnote)
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
              Circle().fill(palette.success).frame(width: 7, height: 7)
              Text(copy(.now)).font(SupportFont.meta).foregroundStyle(palette.success)
                .supportLine(12, 21, .caption1)
            }
          }
          .padding(.vertical, 12).padding(.horizontal, 14)
        }
        if ai && showTeam { Rectangle().fill(palette.line).frame(height: 1) }
        if showTeam, let team {
          HStack(spacing: 12) {
            if !team.members.isEmpty {
              SupportPeople(client: store.client, members: team.members, size: 26)
            }
            VStack(alignment: .leading, spacing: 0) {
              Text(copy(.team)).font(SupportFont.body.weight(.semibold)).foregroundStyle(palette.fg)
                .supportLine(16, 21, .body)
              if let label = team.replyMinutes.map({ copy(.repliesInAbout, "\($0)") }) ?? team.replyTimeLabel {
                Text(label).font(SupportFont.label).foregroundStyle(palette.muted)
                  .supportLine(13, 21, .footnote)
              }
            }
            Spacer(minLength: 0)
          }
          .padding(.vertical, 12).padding(.horizontal, 14)
        }
      }
      .accessibilityElement(children: .combine)
    }
  }
  private func askField(_ copy: SupportCopy) -> some View {
    let draft = store.draft(conversationID: "new")
    let empty = draft.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    return VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 10) {
        TextField(
          copy(.ask),
          text: Binding(
            get: { store.draft(conversationID: "new").body },
            set: { store.edit(conversationID: "new", body: $0) }),
          prompt: Text(copy(.ask)).foregroundColor(palette.muted)
        )
        .textFieldStyle(.plain)
        .font(SupportFont.body)
        .foregroundStyle(palette.fg)
        .submitLabel(.send)
        .focused($askFocused)
        .onSubmit { send() }
        .disabled(store.expired || draft.sending)
        Button {
          if empty { askFocused = true } else { send() }
        } label: {
          ZStack {
            Circle().fill(palette.accent)
            if draft.sending {
              ProgressView().controlSize(.small).tint(palette.onAccent)
            } else {
              SupportIconView(.send, size: 18, stroke: 2.2).foregroundStyle(palette.onAccent)
            }
          }
          .frame(width: SupportStyle.send, height: SupportStyle.send)
          .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(draft.sending || store.expired)
        .accessibilityLabel(copy(.send))
      }
      .padding(.leading, 16)
      .padding(.trailing, 7)
      .frame(height: 50)
      .background(palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
      .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(palette.line))
      if let failure = store.rooms["new"]?.error {
        Text(copy.failure(failure)).font(SupportFont.label).foregroundStyle(palette.danger)
      }
    }
  }
  private func send() {
    let stamp = store.epoch
    Task {
      guard stamp == store.epoch,
        let id = await store.send(conversationID: nil, expectedGeneration: stamp)
      else { return }
      open(.conversation(id))
    }
  }
  private func continueCard(_ conversation: SupportConversation, _ copy: SupportCopy) -> some View {
    Button {
      open(.conversation(conversation.id))
    } label: {
      SupportCard {
        HStack(spacing: 12) {
          SupportAvatar(
            client: store.client, logo: store.branding?.messenger.logoReference, brand: store.branding?.brandName, size: 36,
            sparkle: conversation.aiState == "answering" || conversation.aiState == "waiting_for_person")
          VStack(alignment: .leading, spacing: 2) {
            Text(copy(.continueLabel)).font(SupportFont.meta).foregroundStyle(palette.muted)
              .supportLine(12, 21, .caption1)
            Text(conversation.displayTitle ?? copy(.support))
              .font(SupportFont.body.weight(.semibold)).foregroundStyle(palette.fg).lineLimit(1)
              .supportLine(16, 21, .body)
            if let status = conversation.continueStatus {
              Text(status.text(copy, replyMinutes: store.availability?.team?.replyMinutes))
                .font(SupportFont.label)
                .foregroundStyle(status.waiting ? palette.warning : palette.muted)
                .lineLimit(1)
                .supportLine(13, 21, .footnote)
            }
          }
          Spacer(minLength: 0)
          if conversation.unreadCount > 0 {
            Circle().fill(palette.accent).frame(width: 9, height: 9)
              .accessibilityLabel("\(conversation.unreadCount) \(copy(.unread))")
          }
        }
        .padding(.vertical, 12).padding(.horizontal, 14)
      }
    }
    .buttonStyle(.plain)
  }
  private func quickQuestions(_ questions: [String], _ copy: SupportCopy) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(copy(.quickQuestions)).font(SupportFont.label.weight(.medium)).foregroundStyle(palette.muted)
        .supportLine(13, 21, .footnote)
      SupportCard {
        ForEach(Array(questions.enumerated()), id: \.offset) { index, question in
          if index > 0 { Rectangle().fill(palette.line).frame(height: 1) }
          Button {
            guard asking == nil else { return }
            asking = question
            Task {
              let id = await store.ask(question)
              asking = nil
              if let id { open(.conversation(id)) }
            }
          } label: {
            HStack(spacing: 8) {
              Text(question).font(SupportFont.body).foregroundStyle(palette.fg)
                .multilineTextAlignment(.leading)
              Spacer(minLength: 0)
              if asking == question {
                ProgressView().controlSize(.small)
              } else {
                SupportIconView(.chevronRight, size: 16, stroke: 1.8).foregroundStyle(palette.muted)
              }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 46)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .disabled(store.expired || asking != nil)
        }
      }
    }
  }
}
