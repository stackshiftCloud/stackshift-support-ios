import SwiftUI

@available(iOS 16.0, macOS 13.0, *)
public struct SupportConversationView: View {
  @StateObject private var store: SupportMessengerStore
  private let conversationID: String?
  private let locale: SupportLocale
  private let themed: Bool
  private let created: (String) -> Void
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.colorScheme) private var systemScheme
  @Environment(\.supportPalette) private var inherited
  @Environment(\.dismiss) private var dismiss
  @State private var following = true
  @State private var settled = false
  public init(client: StackshiftSupportClient, conversationID: String, locale: SupportLocale = .en)
  {
    _store = StateObject(wrappedValue: SupportMessengerStore(client: client))
    self.conversationID = conversationID
    self.locale = locale
    themed = true
    created = { _ in }
  }
  public init(store: SupportMessengerStore, conversationID: String, locale: SupportLocale = .en) {
    _store = StateObject(wrappedValue: store)
    self.conversationID = conversationID
    self.locale = locale
    themed = false
    created = { _ in }
  }
  init(
    store: SupportMessengerStore, newConversationLocale locale: SupportLocale,
    created: @escaping (String) -> Void
  ) {
    _store = StateObject(wrappedValue: store)
    conversationID = nil
    self.locale = locale
    themed = false
    self.created = created
  }
  private var key: String { conversationID ?? "new" }
  public var body: some View {
    let palette =
      themed
      ? SupportPalette(
        dark: SupportPalette.resolve(
          host: nil, workspace: store.branding?.messenger.theme, system: systemScheme),
        accentHex: store.branding?.messenger.primaryColor) : inherited
    content
      .modifier(
        SupportCallLayer(
          calls: store.calls, conversationID: conversationID,
          brand: SupportThreadSlots.brand(store, locale), locale: locale)
      )
      .environment(\.supportPalette, palette)
      .background(palette.bg.ignoresSafeArea())
      .toolbar { header(palette) }
      .navigationTitle(store.branding?.brandName ?? SupportCopy(locale: locale)(.support))
      .supportInlineTitle(palette)
      .navigationBarBackButtonHidden(true)
      .tint(palette.accentText)
      .onAppear { if themed { store.locale = locale } }
      .task { if themed { await store.loadBranding() } }
      .task(id: "\(key):\(scenePhase)") {
        guard let conversationID else { return }
        if scenePhase == .active { await store.poll(conversationID: conversationID) }
      }
      .onChange(of: scenePhase) { phase in
        if phase != .active, let conversationID { store.setVisible(conversationID, sequence: nil) }
      }
      .onDisappear { if let conversationID { store.setVisible(conversationID, sequence: nil) } }
      .onReceive(NotificationCenter.default.publisher(for: .stackshiftSupportRefresh)) { _ in
        guard let conversationID else { return }
        Task { await store.refresh(conversationID: conversationID) }
      }
  }
  @ToolbarContentBuilder private func header(_ palette: SupportPalette) -> some ToolbarContent {
    let copy = SupportCopy(locale: locale)
    SupportPlainItem(placement: .navigation) {
      Button {
        dismiss()
      } label: {
        HStack(spacing: 4) {
          SupportIconView(.back, size: 24, stroke: 2.2)
          Text(copy(.messages)).font(.system(size: 17))
        }
        .foregroundStyle(palette.accentText)
        .lineLimit(1)
        .fixedSize()
        .frame(minHeight: 44)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .layoutPriority(1)
    }
    SupportPlainItem(placement: .principal) {
      VStack(spacing: 0) {
        HStack(spacing: 6) {
          SupportAvatar(
            client: store.client, logo: store.branding?.messenger.logoReference, brand: store.branding?.brandName, size: 20, sparkle: false)
          Text(store.branding?.brandName ?? copy(.support))
            .font(.system(size: 16, weight: .semibold)).foregroundStyle(palette.fg).lineLimit(1)
        }
        .frame(minHeight: 21)
        let sub = store.headerSubline(copy)
        if !sub.isEmpty {
          Text(sub).font(.system(size: 11)).foregroundStyle(palette.muted).lineLimit(1)
            .supportLine(11, 13)
            .minimumScaleFactor(0.85).allowsTightening(true).fixedSize(horizontal: false, vertical: true)
        }
      }
      .accessibilityElement(children: .combine)
    }
    SupportPlainItem(placement: .primaryAction) {
      HStack(spacing: 0) {
        SupportThreadSlots.header(store, conversationID, locale)
        if let conversationID {
          Menu {
            Button(copy(.reload)) { Task { await store.refresh(conversationID: conversationID) } }
            Button(copy(.latest)) {
              Task { await store.refresh(conversationID: conversationID, latest: true) }
            }
          } label: {
            SupportIconView(.moreHorizontal, size: 24, stroke: 1)
              .foregroundStyle(palette.accentText)
              .frame(width: SupportStyle.control, height: SupportStyle.control)
          }
          .menuStyle(.borderlessButton)
          .menuIndicator(.hidden)
          .accessibilityLabel(copy(.more))
        }
      }
    }
  }
  @ViewBuilder private var content: some View {
    let copy = SupportCopy(locale: locale)
    let room = store.rooms[key] ?? SupportRoom()
    if store.expired {
      SupportStateView(
        icon: .user, title: copy(.loadErrorTitle),
        detail: copy(.expired))
    } else {
      VStack(spacing: 0) {
        SupportHairline()
        if room.error == .offline {
          SupportStrip(icon: .offline, text: copy(.offlineBanner), warning: true)
        }
        SupportThreadSlots.strip(store, conversationID, locale)
        transcript(room, copy)
        bottom(room, copy)
      }
    }
  }
  private func transcript(_ room: SupportRoom, _ copy: SupportCopy) -> some View {
    GeometryReader { viewport in
      ScrollViewReader { proxy in
        List {
          Group {
            if let conversationID {
              SupportCaseView(store: store, conversationID: conversationID, locale: locale)
            }
            if room.previous != nil, let conversationID {
              Button(copy(.older)) {
                let anchor = room.messages.first?.id
                Task {
                  await store.refresh(conversationID: conversationID, older: true)
                  if let anchor { proxy.scrollTo(anchor, anchor: .top) }
                }
              }
              .font(SupportFont.label.weight(.medium))
              .frame(maxWidth: .infinity, minHeight: SupportStyle.control)
              .disabled(room.loading)
            }
            if room.loading && room.messages.isEmpty {
              ProgressView(copy(.loading)).frame(maxWidth: .infinity)
            }
            if let failure = room.error, failure != .offline, conversationID != nil {
              VStack(spacing: 8) {
                Text(copy.failure(failure)).font(SupportFont.label)
                SupportOutlineButton(title: copy(.retry)) {
                  if let conversationID { Task { await store.refresh(conversationID: conversationID) } }
                }
                .fixedSize()
              }
              .frame(maxWidth: .infinity)
            }
            if room.messages.isEmpty && !room.loading && room.draft.intent == nil {
              Text(conversationID == nil ? copy(.emptyDetail) : copy(.noMessages))
                .font(SupportFont.label).frame(maxWidth: .infinity).padding(.vertical, 24)
            }
            ForEach(SupportTimeline.entries(room, copy: copy)) { entry in
              entryView(entry, room, copy, width: viewport.size.width - 32)
                .id(entry.id)
                .background {
                  if entry.id == room.messages.last?.id, let last = room.messages.last {
                    GeometryReader { position in
                      Color.clear.preference(
                        key: SupportTailPreference.self,
                        value: SupportTailBounds(
                          frame: position.frame(in: .named("support-transcript")),
                          sequence: last.sequence))
                    }
                  }
                }
            }
            if let intent = room.draft.intent {
              SupportPendingBubble(
                text: intent.body, sending: room.draft.sending, failed: room.draft.failed, locale: locale,
                width: viewport.size.width - 32)
            }
          }
          .listRowSeparator(.hidden)
          .listRowBackground(Color.clear)
          .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 2, trailing: 16))
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .environment(\.defaultMinListRowHeight, 0)
        .coordinateSpace(name: "support-transcript")
        .onPreferenceChange(SupportTailPreference.self) { value in
          guard let conversationID else { return }
          let visible =
            value.sequence > 0 && value.frame.maxY > 0 && value.frame.maxY <= viewport.size.height
          following = visible
          if visible { settled = true }
          store.setVisible(
            conversationID, sequence: scenePhase == .active && visible ? value.sequence : nil)
        }
        .onChange(of: room.messages.last?.id) { last in
          if following || !settled || room.messages.count <= 1, let last {
            proxy.scrollTo(last, anchor: .bottom)
          }
        }
        .onAppear {
          if let last = room.messages.last?.id { proxy.scrollTo(last, anchor: .bottom) }
        }
        .onChange(of: room.latestRevision) { _ in
          if let last = room.messages.last?.id { proxy.scrollTo(last, anchor: .bottom) }
        }
        .supportKeyboardShown {
          guard let last = SupportTimeline.entries(room, copy: copy).last?.id else { return }
          withAnimation { proxy.scrollTo(last, anchor: .bottom) }
        }
      }
    }
  }
  @ViewBuilder private func entryView(
    _ entry: SupportTimeline.Entry, _ room: SupportRoom, _ copy: SupportCopy, width: CGFloat
  ) -> some View {
    switch entry.kind {
    case .day(let label):
      SupportDivider(text: label)
    case .handover(let handover):
      VStack(spacing: 8) {
        SupportDivider(text: copy(.handedOver))
        if !handover.checks.isEmpty { SupportFindingsCard(checks: handover.checks, locale: locale) }
      }
    case .identity:
      SupportIdentityCard(store: store, locale: locale)
    case .message(let message, let position):
      SupportMessageRow(
        store: store, message: message, position: position,
        seen: seen(message, room), locale: locale, width: width)
    case .actions(let message):
      SupportAnswerActions(store: store, message: message, locale: locale) { text in
        Task { await store.reply(text, conversationID: message.conversationID) }
      }
    }
  }
  private func seen(_ message: SupportMessage, _ room: SupportRoom) -> Bool {
    guard message.authorType == "contact", let read = room.detail?.staffReadSequence else { return false }
    return message.id == room.messages.last(where: { $0.authorType == "contact" })?.id
      && read >= message.sequence
  }
  @ViewBuilder private func bottom(_ room: SupportRoom, _ copy: SupportCopy) -> some View {
    VStack(spacing: 0) {
      if settled, !following, let conversationID {
        Button {
          Task { await store.refresh(conversationID: conversationID, latest: true) }
        } label: {
          SupportLatestPill(text: copy(.latest))
        }
        .buttonStyle(.plain)
        .frame(minHeight: SupportStyle.control)
        .disabled(room.loading)
      }
      if room.detail?.aiState == "waiting_for_person" {
        SupportWaitingStrip(
          store: store, label: room.detail?.handover?.expectedWaitLabel, locale: locale)
      }
      if room.state == "resolved" {
        SupportStrip(icon: .check, text: copy(.resolved))
      }
      if room.state == "closed" {
        SupportStrip(icon: .lock, text: copy(.closed))
      } else if room.error != .denied {
        SupportComposer(store: store, conversationID: conversationID, locale: locale) { id in
          created(id)
        }
        .background(SupportComposerBackground())
      }
    }
  }
}

struct SupportTailBounds: Equatable {
  var frame: CGRect = .zero
  var sequence = 0
}
struct SupportTailPreference: PreferenceKey {
  static var defaultValue: SupportTailBounds { SupportTailBounds() }
  static func reduce(value: inout SupportTailBounds, nextValue: () -> SupportTailBounds) {
    value = nextValue()
  }
}
