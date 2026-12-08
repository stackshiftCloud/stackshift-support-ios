import SwiftUI

@available(iOS 16.0, macOS 13.0, *)
struct SupportPlainItem<Content: View>: ToolbarContent {
  let placement: ToolbarItemPlacement
  @ViewBuilder let content: () -> Content
  var body: some ToolbarContent {
    if #available(iOS 26.0, macOS 26.0, *) {
      ToolbarItem(placement: placement, content: content).sharedBackgroundVisibility(.hidden)
    } else {
      ToolbarItem(placement: placement, content: content)
    }
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportTabBar: View {
  @Environment(\.supportPalette) private var palette
  @Binding var tab: SupportTab
  let unread: Int
  let locale: SupportLocale
  var body: some View {
    let copy = SupportCopy(locale: locale)
    HStack(spacing: 0) {
      item(.home, copy(.home), .home, badge: 0)
      item(.messages, copy(.messages), .messages, badge: unread)
      item(.help, copy(.help), .help, badge: 0)
    }
    .padding(.horizontal, 8)
    .frame(height: 50)
    .background(palette.surface)
    .overlay(alignment: .top) { Rectangle().fill(palette.line).frame(height: 1) }
  }
  private func item(_ value: SupportTab, _ title: String, _ icon: SupportIcon, badge: Int) -> some View {
    let active = tab == value
    return Button {
      tab = value
    } label: {
      VStack(spacing: 4) {
        SupportIconView(icon, size: 22, stroke: 1.8)
          .frame(width: 56, height: 30)
          .overlay(alignment: .topTrailing) {
            if badge > 0 {
              Text(badge > 99 ? "99+" : "\(badge)")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 4)
                .frame(minWidth: 16, minHeight: 16)
                .background(palette.badge, in: Capsule())
                .offset(x: 9, y: -4)
            }
          }
        Text(title).font(.system(size: 10, weight: .medium))
      }
      .foregroundStyle(active ? palette.accentText : palette.muted)
      .frame(maxWidth: .infinity, minHeight: 44)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(badge > 0 ? "\(title), \(badge) \(SupportCopy(locale: locale)(.unread))" : title)
    .accessibilityAddTraits(active ? [.isButton, .isSelected] : .isButton)
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportHairline: View {
  @Environment(\.supportPalette) private var palette
  var body: some View { Rectangle().fill(palette.line).frame(height: 1) }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportGrabber: View {
  @Environment(\.supportPalette) private var palette
  var body: some View {
    Capsule().fill(palette.strong).frame(width: 36, height: 5)
      .frame(maxWidth: .infinity)
      .padding(.top, 6)
      .accessibilityHidden(true)
  }
}

private struct SupportGrabberKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
  var supportGrabber: Bool {
    get { self[SupportGrabberKey.self] }
    set { self[SupportGrabberKey.self] = newValue }
  }
}

extension SupportMessengerStore {
  func headerSubline(_ copy: SupportCopy) -> String {
    if let minutes = availability?.team?.replyMinutes { return copy(.teamInAbout, "\(minutes)") }
    return availability?.team?.replyTimeLabel ?? ""
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportMark: View {
  let size: CGFloat
  var body: some View {
    let unit = size / 16
    ZStack(alignment: .topLeading) {
      ForEach(Array([("#7f0df2", 1.5), ("#a18bc7", 6.3), ("#6a5a8a", 11.1)].enumerated()), id: \.offset) {
        _, bar in
        RoundedRectangle(cornerRadius: 1.7 * unit)
          .fill(SupportRGB(hex: bar.0)!.color)
          .frame(width: 14 * unit, height: 3.4 * unit)
          .offset(x: unit, y: bar.1 * unit)
      }
    }
    .frame(width: size, height: size, alignment: .topLeading)
    .accessibilityHidden(true)
  }
}
