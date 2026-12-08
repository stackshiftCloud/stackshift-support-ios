import SwiftUI

enum SupportTab: Hashable { case home, messages, help }
enum SupportRoute: Hashable {
  case conversation(String)
  case new
  case article(SupportKnowledgeResult)
}

@available(iOS 16.0, macOS 13.0, *)
public struct SupportMessengerView: View {
  @StateObject private var store: SupportMessengerStore
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.colorScheme) private var systemScheme
  @Environment(\.dismiss) private var dismiss
  @Environment(\.isPresented) private var isPresented
  @State private var tab = SupportTab.home
  @State private var path: [SupportRoute] = []
  @State private var helpPath: [SupportRoute] = []
  @State private var keyboard = false
  @State private var drag: CGFloat = 0
  @Environment(\.supportGrabber) private var grabber
  private let locale: SupportLocale
  private let colorScheme: ColorScheme?
  public init(
    client: StackshiftSupportClient, locale: SupportLocale = .en, colorScheme: ColorScheme? = nil
  ) {
    _store = StateObject(wrappedValue: SupportMessengerStore(client: client))
    self.locale = locale
    self.colorScheme = colorScheme
  }
  public var body: some View {
    let forced = SupportPalette.forced(host: colorScheme, workspace: store.branding?.messenger.theme)
    let palette = SupportPalette(
      dark: forced.map { $0 == .dark } ?? (systemScheme == .dark),
      accentHex: store.branding?.messenger.primaryColor)
    let close: (() -> Void)? = isPresented ? { dismiss() } : nil
    let bar =
      !(tab == .messages && !path.isEmpty) && !(tab == .help && !helpPath.isEmpty)
    VStack(spacing: 0) {
      if grabber && tab == .home {
        SupportGrabber()
          .frame(height: 11, alignment: .top)
          .contentShape(Rectangle())
          .gesture(
            DragGesture()
              .onChanged { drag = max(0, $0.translation.height) }
              .onEnded { value in
                if value.translation.height > 120 { dismiss() }
                drag = 0
              })
      }
      ZStack {
        SupportHomeView(
          store: store, locale: locale, close: close,
          open: { route in
            tab = .messages
            path = [route]
          },
          search: { tab = .help }
        )
        .supportTabContent(tab == .home)
        NavigationStack(path: $path) {
          SupportMessagesView(store: store, locale: locale, close: close) { path.append($0) }
            .navigationDestination(for: SupportRoute.self) { route in destination(route) }
        }
        .supportTabContent(tab == .messages)
        NavigationStack(path: $helpPath) {
          SupportHelpView(store: store, locale: locale, close: close) { helpPath.append($0) }
            .navigationDestination(for: SupportRoute.self) { route in destination(route) }
        }
        .supportTabContent(tab == .help)
      }
      .tint(palette.accentText)
      VStack(spacing: 0) {
        if bar { SupportTabBar(tab: $tab, unread: store.totalUnread, locale: locale) }
        if store.branding?.showAttribution == true && !keyboard {
          SupportAttribution(locale: locale)
        }
      }
      .background((bar ? palette.surface : palette.bg).ignoresSafeArea(edges: .bottom))
    }
    .background(palette.bg.ignoresSafeArea())
    .offset(y: drag)
    .environment(\.supportPalette, palette)
    .preferredColorScheme(forced)
    .presentationDragIndicator(tab == .home ? .visible : .hidden)
    .task { await store.loadBranding() }
    .onAppear { store.locale = locale }
    .task(id: "\(store.epoch):\(store.expired)") { await store.loadPresence(locale: locale) }
    .task(id: scenePhase) { if scenePhase == .active { await store.poll() } }
    .onOpenURL { url in if let id = store.client.conversationID(from: url) { show(id) } }
    .onReceive(NotificationCenter.default.publisher(for: .stackshiftSupportOpenConversation)) {
      event in
      guard (event.object as? StackshiftSupportClient) === store.client else { return }
      if let id = store.client.navigation.take() { show(id) }
    }
    .onAppear { if let id = store.client.navigation.take() { show(id) } }
    .onReceive(store.client.callRequests.$requested) { requested in
      guard let requested else { return }
      Task { if let id = await store.calls.open(callID: requested) { show(id) } }
    }
    .onReceive(NotificationCenter.default.publisher(for: .stackshiftSupportRefresh)) { event in
      Task {
        await store.notificationReceived(
          conversationID: event.userInfo?["conversation_id"] as? String)
      }
    }
    .supportKeyboard($keyboard)
    .onChange(of: store.epoch) { _ in path = [] }
    .onChange(of: store.expired) { expired in if expired { path = [] } }
  }
  private func show(_ id: String) {
    tab = .messages
    path = [.conversation(id)]
  }
  @ViewBuilder private func destination(_ route: SupportRoute) -> some View {
    switch route {
    case .conversation(let id):
      SupportConversationView(store: store, conversationID: id, locale: locale)
    case .new:
      SupportConversationView(store: store, newConversationLocale: locale) { id in
        if let index = path.lastIndex(of: .new) { path[index] = .conversation(id) }
      }
    case .article(let result):
      SupportArticleView(store: store, result: result, locale: locale)
    }
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportMessagesView: View {
  @ObservedObject var store: SupportMessengerStore
  @Environment(\.supportPalette) private var palette
  let locale: SupportLocale
  let close: (() -> Void)?
  let push: (SupportRoute) -> Void
  var body: some View {
    let copy = SupportCopy(locale: locale)
    Group {
      if store.expired {
        SupportStateView(
          icon: .user, title: copy(.loadErrorTitle),
          detail: copy(.expired))
      } else if store.conversations.isEmpty, let failure = store.failure {
        SupportStateView(
          icon: .error, title: copy(.loadErrorTitle),
          detail: failure == .offline ? copy(.loadErrorDetail) : copy.failure(failure), danger: true,
          actionTitle: copy(.retry), accentAction: false
        ) { Task { await store.refreshConversations() } }
      } else if store.conversations.isEmpty && !store.loading {
        SupportStateView(
          icon: .messages, title: copy(.emptyTitle), detail: copy(.emptyDetail),
          actionTitle: copy(.ask)
        ) { push(.new) }
      } else {
        List {
          ForEach(store.conversations) { conversation in
            Button {
              push(.conversation(conversation.id))
            } label: {
              SupportConversationRow(store: store, conversation: conversation, locale: locale)
                .padding(.vertical, 14)
                .padding(.horizontal, 16)
                .overlay(alignment: .top) {
                  if conversation.id != store.conversations.first?.id { SupportHairline() }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .listRowBackground(palette.bg)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets())
          }
          if store.loading {
            ProgressView(copy(.loading)).frame(maxWidth: .infinity).listRowBackground(palette.bg)
              .listRowSeparator(.hidden)
          }
          if store.nextCursor != nil {
            Button(copy(.loadMore)) { Task { await store.refreshConversations(older: true) } }
              .font(SupportFont.label.weight(.medium))
              .foregroundStyle(palette.fg2)
              .frame(maxWidth: .infinity, minHeight: SupportStyle.control)
              .disabled(store.loading)
              .listRowBackground(palette.bg)
              .listRowSeparator(.hidden)
          }
          if let failure = store.failure {
            Text(copy.failure(failure)).font(SupportFont.label).foregroundStyle(palette.muted)
              .listRowBackground(palette.bg).listRowSeparator(.hidden)
          }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .refreshable { await store.refreshConversations() }
      }
    }
    .background(palette.bg.ignoresSafeArea())
    .navigationTitle(copy(.messages))
    .supportLargeTitle(palette)
    .toolbar {
      if let close {
        SupportPlainItem(placement: .cancellationAction) {
          Button(action: close) {
            Text(copy(.close)).font(.system(size: 17)).foregroundStyle(palette.accentText)
              .lineLimit(1)
              .fixedSize()
              .frame(minHeight: 44)
          }
          .buttonStyle(.plain)
        }
      }
      SupportPlainItem(placement: .primaryAction) {
        Button {
          push(.new)
        } label: {
          SupportIconView(.compose, size: 22, stroke: 1.8)
            .foregroundStyle(palette.accentText)
            .frame(width: 44, height: 44, alignment: .trailing)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(copy(.newConversation))
        .disabled(store.expired)
      }
    }
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportConversationRow: View {
  @ObservedObject var store: SupportMessengerStore
  @Environment(\.supportPalette) private var palette
  let conversation: SupportConversation
  let locale: SupportLocale
  var body: some View {
    let copy = SupportCopy(locale: locale)
    let unread = conversation.unreadCount > 0
    let line = SupportFont.size(21, .body)
    HStack(alignment: .top, spacing: 12) {
      avatar
      VStack(alignment: .leading, spacing: 3) {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Text(conversation.displayTitle ?? copy(.support))
            .font(SupportFont.body.weight(.semibold))
            .foregroundStyle(palette.fg)
            .lineLimit(1)
            .frame(minHeight: line)
          Spacer(minLength: 0)
          Text(copy.listTime(conversation.lastActivityAt))
            .font(SupportFont.meta).foregroundStyle(palette.muted)
            .frame(minHeight: line)
        }
        if let preview = conversation.secondaryPreview {
          Text(prefixed(preview, copy)).font(SupportFont.label).foregroundStyle(palette.muted).lineLimit(1)
            .frame(minHeight: line)
        }
        let chip = chip(copy)
        if chip != nil || unread {
          HStack(spacing: 8) {
            if let chip { SupportChip(text: chip.0, tone: chip.1) }
            Spacer(minLength: 0)
            if unread {
              Circle().fill(palette.accent).frame(width: 9, height: 9)
                .accessibilityLabel("\(conversation.unreadCount) \(copy(.unread))")
            }
          }
          .padding(.top, 3)
        }
      }
    }
    .contentShape(Rectangle())
  }
  @ViewBuilder private var avatar: some View {
    if conversation.lastMessageAuthorType == "staff", conversation.lastMessageAIGenerated != true,
      let name = conversation.lastMessageAuthorName, !name.isEmpty
    {
      SupportInitials(name: name, size: 40, font: 15)
        .padding(2).background(palette.bg, in: Circle()).padding(-2)
    } else {
      SupportAvatar(
        client: store.client, logo: store.branding?.messenger.logoReference, brand: store.branding?.brandName, size: 40,
        sparkle: conversation.lastMessageAIGenerated == true || conversation.aiState == "answering"
          || conversation.aiState == "waiting_for_person")
    }
  }
  private func prefixed(_ preview: String, _ copy: SupportCopy) -> String {
    if conversation.lastMessageAIGenerated == true { return "\(copy(.aiPrefix)): \(preview)" }
    if conversation.lastMessageAuthorType == "staff", let name = conversation.lastMessageAuthorName,
      !name.isEmpty
    {
      return "\(name.split(separator: " ").first.map(String.init) ?? name): \(preview)"
    }
    return preview
  }
  private func chip(_ copy: SupportCopy) -> (String, SupportChip.Tone)? {
    if conversation.state == "resolved" || conversation.state == "closed" {
      return (copy(.resolvedChip), .neutral)
    }
    if conversation.aiState == "waiting_for_person" { return (copy(.waitingForTeam), .warning) }
    if conversation.lastMessageAIGenerated == true { return (copy(.answeredByAI), .accent) }
    return nil
  }
}

extension SupportConversation {
  var displayTitle: String? { title ?? lastMessagePreview }
  var secondaryPreview: String? { title != nil ? lastMessagePreview : nil }
}
extension SupportMessengerConfig {
  var logoReference: String? { logoAssetPath ?? logoURL }
}

@available(iOS 16.0, macOS 13.0, *)
extension View {
  func supportTabContent(_ active: Bool) -> some View {
    opacity(active ? 1 : 0).allowsHitTesting(active).accessibilityHidden(!active)
  }
  @ViewBuilder func supportLargeTitle(_ palette: SupportPalette) -> some View {
    #if os(iOS)
      self.navigationBarTitleDisplayMode(.large)
        .toolbarBackground(palette.bg, for: .navigationBar)
    #else
      self
    #endif
  }
  @ViewBuilder func supportInlineTitle(_ palette: SupportPalette) -> some View {
    #if os(iOS)
      self.navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(palette.bg, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    #else
      self
    #endif
  }
  @ViewBuilder func supportKeyboard(_ visible: Binding<Bool>) -> some View {
    #if os(iOS)
      self
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
          visible.wrappedValue = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
          visible.wrappedValue = false
        }
    #else
      self
    #endif
  }
  @ViewBuilder func supportKeyboardShown(_ action: @escaping () -> Void) -> some View {
    #if os(iOS)
      self.onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
        action()
      }
    #else
      self
    #endif
  }
}
