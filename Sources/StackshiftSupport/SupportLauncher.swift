import SwiftUI

@available(iOS 16.0, macOS 13.0, *)
public struct SupportLauncher: View {
  @StateObject private var store: SupportMessengerStore
  @Environment(\.colorScheme) private var systemScheme
  private let locale: SupportLocale
  private let colorScheme: ColorScheme?
  private let showsPreview: Bool
  private let action: () -> Void
  public init(
    client: StackshiftSupportClient, locale: SupportLocale = .en, colorScheme: ColorScheme? = nil,
    showsPreview: Bool = true, action: @escaping () -> Void
  ) {
    _store = StateObject(wrappedValue: SupportMessengerStore(client: client))
    self.locale = locale
    self.colorScheme = colorScheme
    self.showsPreview = showsPreview
    self.action = action
  }
  public var body: some View {
    let copy = SupportCopy(locale: locale)
    let palette = SupportPalette(
      dark: SupportPalette.resolve(
        host: colorScheme, workspace: store.branding?.messenger.theme, system: systemScheme),
      accentHex: store.branding?.messenger.primaryColor)
    let unread = store.conversations.first { $0.unreadCount > 0 }
    VStack(alignment: .trailing, spacing: 12) {
      if showsPreview, let unread, let body = unread.lastMessagePreview ?? unread.displayTitle {
        let ai = unread.lastMessageAIGenerated == true || unread.aiState == "answering"
        let name =
          ai ? copy(.ai) : unread.lastMessageAuthorName.flatMap { $0.isEmpty ? nil : $0 } ?? copy(.team)
        Button(action: action) {
          HStack(alignment: .top, spacing: 10) {
            if !ai, let person = unread.lastMessageAuthorName, !person.isEmpty {
              SupportInitials(name: person, size: 32, font: 12)
            } else {
              SupportAvatar(
                client: store.client, logo: store.branding?.messenger.logoReference, brand: store.branding?.brandName, size: 32, sparkle: ai)
            }
            VStack(alignment: .leading, spacing: 2) {
              Text("\(name) · \(when(unread.lastActivityAt, copy))")
                .font(.system(size: 12)).foregroundStyle(palette.muted)
                .supportLine(12, 21)
              Text(body).font(.system(size: 14)).foregroundStyle(palette.fg)
                .supportLine(14, 19)
                .lineLimit(3).multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
          }
          .padding(.vertical, 12).padding(.horizontal, 14)
          .frame(width: 300, alignment: .leading)
          .background(palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
          .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(palette.line))
          .shadow(color: .black.opacity(0.35), radius: 16, y: 12)
        }
        .buttonStyle(.plain)
      }
      Button(action: action) {
        SupportIconView(.launcher, size: 24, stroke: 2)
          .foregroundStyle(palette.onAccent)
          .frame(width: SupportStyle.launcher, height: SupportStyle.launcher)
          .background(palette.accent, in: Circle())
          .shadow(color: .black.opacity(0.35), radius: 9, y: 6)
          .overlay(alignment: .topTrailing) {
            if store.totalUnread > 0 {
              SupportCountBadge(count: store.totalUnread)
                .overlay(Capsule().stroke(palette.bg, lineWidth: 2))
                .offset(x: 4, y: -4)
            }
          }
      }
      .buttonStyle(.plain)
      .accessibilityLabel(
        store.totalUnread > 0
          ? "\(copy(.openSupport)), \(store.totalUnread) \(copy(.unread))" : copy(.openSupport))
    }
    .environment(\.supportPalette, palette)
    .task { await store.loadBranding() }
    .task(id: "\(store.epoch):\(store.expired)") { await store.refreshConversations() }
    .onReceive(NotificationCenter.default.publisher(for: .stackshiftSupportRefresh)) { _ in
      Task { await store.refreshConversations() }
    }
  }
}

private func when(_ value: String, _ copy: SupportCopy) -> String {
  let text = copy.listTime(value)
  return text == copy(.now) ? text.lowercased() : text
}

@available(iOS 16.0, macOS 13.0, *)
extension View {
  public func stackshiftSupport(
    isPresented: Binding<Bool>, client: StackshiftSupportClient, locale: SupportLocale = .en,
    colorScheme: ColorScheme? = nil
  ) -> some View {
    onReceive(client.callRequests.$requested) { requested in
      if requested != nil, client.callMedia != nil { isPresented.wrappedValue = true }
    }
    .supportCallCover(isPresented: isPresented) {
      SupportMessengerView(client: client, locale: locale, colorScheme: colorScheme)
        .environment(\.supportGrabber, true)
    }
  }
}
