import SwiftUI

struct SupportRGB: Equatable {
  var red: Double
  var green: Double
  var blue: Double
  var alpha: Double = 1
  init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
    self.red = red
    self.green = green
    self.blue = blue
    self.alpha = alpha
  }
  init?(hex: String?) {
    guard let hex else { return nil }
    var value = hex.trimmingCharacters(in: .whitespaces)
    if value.hasPrefix("#") { value.removeFirst() }
    if value.count == 3 { value = value.map { "\($0)\($0)" }.joined() }
    guard value.count == 6, let number = UInt32(value, radix: 16) else { return nil }
    red = Double((number >> 16) & 255) / 255
    green = Double((number >> 8) & 255) / 255
    blue = Double(number & 255) / 255
  }
  func mixed(_ amount: Double, with other: SupportRGB) -> SupportRGB {
    SupportRGB(
      red: red * amount + other.red * (1 - amount),
      green: green * amount + other.green * (1 - amount),
      blue: blue * amount + other.blue * (1 - amount))
  }
  var luminance: Double {
    func linear(_ channel: Double) -> Double {
      channel <= 0.03928 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
  }
  var color: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha) }
}

struct SupportPalette {
  static let defaultAccent = SupportRGB(hex: "#7f0df2")!
  let dark: Bool
  let bg: Color
  let surface: Color
  let raised: Color
  let line: Color
  let strong: Color
  let fg: Color
  let fg2: Color
  let muted: Color
  let success: Color
  let warning: Color
  let warningSoft: Color
  let danger: Color
  let badge: Color
  let accent: Color
  let onAccent: Color
  let accentText: Color
  let accentSoft: Color
  let onAccentSoft: Color
  init(dark: Bool, accentHex: String? = nil) {
    let accent = SupportRGB(hex: accentHex) ?? Self.defaultAccent
    let white = SupportRGB(red: 1, green: 1, blue: 1)
    let black = SupportRGB(red: 0, green: 0, blue: 0)
    let page = dark ? SupportRGB(hex: "#121214")! : white
    self.dark = dark
    bg = page.color
    surface = SupportRGB(hex: dark ? "#1b1b1f" : "#f6f6f8")!.color
    raised = SupportRGB(hex: dark ? "#242429" : "#ececf0")!.color
    line = dark ? SupportRGB(red: 1, green: 1, blue: 1, alpha: 0.08).color : SupportRGB(hex: "#e7e6eb")!.color
    strong = SupportRGB(hex: dark ? "#35353d" : "#d7d6de")!.color
    fg = SupportRGB(hex: dark ? "#ffffff" : "#1c1b22")!.color
    fg2 = SupportRGB(hex: dark ? "#d4d4d8" : "#3a3944")!.color
    muted = SupportRGB(hex: dark ? "#a1a1aa" : "#6b6a76")!.color
    success = SupportRGB(hex: dark ? "#34d399" : "#0f7352")!.color
    warning = SupportRGB(hex: dark ? "#fbbf24" : "#8a4f00")!.color
    warningSoft =
      dark ? SupportRGB(red: 251 / 255, green: 191 / 255, blue: 36 / 255, alpha: 0.12).color
      : SupportRGB(hex: "#fdf1dc")!.color
    danger = SupportRGB(hex: dark ? "#f87171" : "#c92a43")!.color
    badge = SupportRGB(hex: dark ? "#ef4444" : "#dc2626")!.color
    self.accent = accent.color
    onAccent = accent.luminance > 0.179 ? SupportRGB(hex: "#111114")!.color : white.color
    accentText = (dark ? accent.mixed(0.45, with: white) : accent.mixed(0.82, with: black)).color
    let soft = dark ? accent.mixed(0.26, with: page) : accent.mixed(0.13, with: white)
    accentSoft = soft.color
    onAccentSoft = fg
  }
  static func forced(host: ColorScheme?, workspace: String?) -> ColorScheme? {
    if let host { return host }
    switch workspace?.lowercased() {
    case "light": return .light
    case "system": return nil
    default: return .dark
    }
  }
  static func resolve(host: ColorScheme?, workspace: String?, system: ColorScheme) -> Bool {
    forced(host: host, workspace: workspace).map { $0 == .dark } ?? (system == .dark)
  }
}

private struct SupportPaletteKey: EnvironmentKey {
  static let defaultValue = SupportPalette(dark: true)
}
extension EnvironmentValues {
  var supportPalette: SupportPalette {
    get { self[SupportPaletteKey.self] }
    set { self[SupportPaletteKey.self] = newValue }
  }
}

enum SupportFont {
  static var greeting: Font { scaled(28, .title1, .bold) }
  static var title: Font { scaled(17, .headline, .semibold) }
  static var body: Font { scaled(16, .body) }
  static var label: Font { scaled(13, .footnote) }
  static var meta: Font { scaled(12, .caption1) }
  static var large: Font { scaled(34, .largeTitle, .bold) }
  #if canImport(UIKit)
    typealias Style = UIFont.TextStyle
    static func size(_ base: CGFloat, _ style: UIFont.TextStyle) -> CGFloat {
      UIFontMetrics(forTextStyle: style).scaledValue(for: base)
    }
    static func lineHeight(_ size: CGFloat) -> CGFloat { UIFont.systemFont(ofSize: size).lineHeight }
  #else
    enum TextStyle { case title1, headline, body, footnote, caption1, largeTitle }
    typealias Style = TextStyle
    static func size(_ base: CGFloat, _ style: TextStyle) -> CGFloat { base }
    static func lineHeight(_ size: CGFloat) -> CGFloat {
      let font = NSFont.systemFont(ofSize: size)
      return font.ascender - font.descender + font.leading
    }
  #endif
  #if canImport(UIKit)
    static func scaled(_ base: CGFloat, _ style: UIFont.TextStyle, _ weight: Font.Weight = .regular) -> Font {
      .system(size: size(base, style), weight: weight)
    }
  #else
    static func scaled(_ base: CGFloat, _ style: TextStyle, _ weight: Font.Weight = .regular) -> Font {
      .system(size: base, weight: weight)
    }
  #endif
}

struct SupportLine: ViewModifier {
  @Environment(\.dynamicTypeSize) private var dynamicType
  let size: CGFloat
  let line: CGFloat
  let style: SupportFont.Style?
  func body(content: Content) -> some View {
    let font = style.map { SupportFont.size(size, $0) } ?? size
    let box = style.map { SupportFont.size(line, $0) } ?? line
    let extra = max(0, box - SupportFont.lineHeight(font))
    content.lineSpacing(extra).padding(.vertical, extra / 2)
  }
}

extension View {
  func supportLine(_ size: CGFloat, _ line: CGFloat, _ style: SupportFont.Style? = nil) -> some View {
    modifier(SupportLine(size: size, line: line, style: style))
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportCard<Content: View>: View {
  @Environment(\.supportPalette) private var palette
  @ViewBuilder var content: Content
  var body: some View {
    VStack(alignment: .leading, spacing: 0) { content }
      .background(palette.surface, in: RoundedRectangle(cornerRadius: SupportStyle.card, style: .continuous))
      .overlay(
        RoundedRectangle(cornerRadius: SupportStyle.card, style: .continuous).strokeBorder(palette.line))
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportBubble<Content: View>: View {
  @Environment(\.supportPalette) private var palette
  let outgoing: Bool
  var insets = EdgeInsets(top: 9, leading: 13, bottom: 9, trailing: 13)
  @ViewBuilder var content: Content
  var body: some View {
    let shape = UnevenRoundedShape(
      topLeading: outgoing ? SupportStyle.bubble : SupportStyle.tail,
      topTrailing: SupportStyle.bubble,
      bottomLeading: SupportStyle.bubble,
      bottomTrailing: outgoing ? SupportStyle.tail : SupportStyle.bubble)
    VStack(alignment: .leading, spacing: SupportStyle.compact) { content }
      .font(SupportFont.body)
      .padding(insets)
      .foregroundStyle(outgoing ? palette.onAccentSoft : palette.fg)
      .background(outgoing ? palette.accentSoft : palette.surface, in: shape)
      .overlay { if !outgoing { shape.stroke(palette.line) } }
  }
}

struct UnevenRoundedShape: Shape {
  var topLeading: CGFloat
  var topTrailing: CGFloat
  var bottomLeading: CGFloat
  var bottomTrailing: CGFloat
  func path(in rect: CGRect) -> Path {
    let limit = min(rect.width, rect.height) / 2
    let tl = min(topLeading, limit)
    let tr = min(topTrailing, limit)
    let bl = min(bottomLeading, limit)
    let br = min(bottomTrailing, limit)
    var path = Path()
    path.move(to: CGPoint(x: rect.minX + tl, y: rect.minY))
    path.addLine(to: CGPoint(x: rect.maxX - tr, y: rect.minY))
    path.addArc(
      tangent1End: CGPoint(x: rect.maxX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.minY + tr),
      radius: tr)
    path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - br))
    path.addArc(
      tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.maxX - br, y: rect.maxY),
      radius: br)
    path.addLine(to: CGPoint(x: rect.minX + bl, y: rect.maxY))
    path.addArc(
      tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.maxY - bl),
      radius: bl)
    path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + tl))
    path.addArc(
      tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.minX + tl, y: rect.minY),
      radius: tl)
    path.closeSubpath()
    return path
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportAvatar: View {
  @Environment(\.supportPalette) private var palette
  let client: StackshiftSupportClient
  let logo: String?
  let brand: String?
  var size: CGFloat = 28
  var sparkle = true
  var radius: CGFloat?
  var body: some View {
    let corner = radius ?? [20: 6, 28: 8, 32: 10, 36: 11, 40: 12][Int(size)].map { CGFloat($0) } ?? size * 0.3
    ZStack(alignment: .bottomTrailing) {
      SupportRemoteImage(client: client, reference: logo) {
        Text(brand?.trimmingCharacters(in: .whitespacesAndNewlines).first.map { String($0).uppercased() } ?? "")
          .font(.system(size: (size * 0.45).rounded(), weight: .semibold))
          .foregroundStyle(.white)
          .frame(width: size, height: size)
          .background(SupportRGB(hex: "#18141f")!.color)
      }
      .frame(width: size, height: size)
      .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
      .overlay(
        RoundedRectangle(cornerRadius: corner, style: .continuous)
          .strokeBorder(SupportRGB(red: 1, green: 1, blue: 1, alpha: 0.08).color))
      if sparkle { SupportAIBadge(tile: size).offset(x: 3, y: 3) }
    }
    .accessibilityHidden(true)
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportAIBadge: View {
  @Environment(\.supportPalette) private var palette
  let tile: CGFloat
  var body: some View {
    let size = [28: 12, 32: 13, 36: 15, 40: 16][Int(tile)].map { CGFloat($0) } ?? (tile * 0.4).rounded()
    let glyph = [28: 7, 32: 8, 36: 10, 40: 11][Int(tile)].map { CGFloat($0) } ?? (size * 0.66).rounded()
    ZStack {
      SupportIconShape(icon: .spark).fill()
      SupportIconShape(icon: .spark)
        .stroke(style: StrokeStyle(lineWidth: 1.6 * glyph / 24, lineCap: .round, lineJoin: .round))
    }
    .foregroundStyle(palette.onAccent)
    .frame(width: glyph, height: glyph)
    .frame(width: size, height: size)
    .background(palette.accent, in: Circle())
    .padding(2)
    .background(palette.bg, in: Circle())
    .accessibilityHidden(true)
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportRemoteImage<Placeholder: View>: View {
  let client: StackshiftSupportClient
  let reference: String?
  @ViewBuilder var placeholder: Placeholder
  @State private var image: Image?
  var body: some View {
    Group {
      if let image { image.resizable().scaledToFill() } else { placeholder }
    }
    .task(id: reference) {
      image = nil
      guard let reference, let data = try? await client.asset(reference) else { return }
      #if canImport(UIKit)
        if let value = UIImage(data: data) { image = Image(uiImage: value) }
      #elseif canImport(AppKit)
        if let value = NSImage(data: data) { image = Image(nsImage: value) }
      #endif
    }
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportPeople: View {
  @Environment(\.supportPalette) private var palette
  let client: StackshiftSupportClient
  let members: [SupportTeamMember]
  var size: CGFloat = 24
  static let tints: [(String, String)] = [("#f4dcae", "#8a5a0d"), ("#f4d3c4", "#8a3d1c"), ("#c9e4e2", "#1d5b55")]
  var body: some View {
    HStack(spacing: size >= 26 ? -5 : -4) {
      ForEach(Array(members.prefix(3).enumerated()), id: \.offset) { _, member in
        SupportRemoteImage(client: client, reference: member.avatarURL) {
          SupportInitials(name: member.displayName, size: size, font: 9)
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .padding(2)
        .background(palette.surface, in: Circle())
        .padding(-2)
      }
    }
    .accessibilityHidden(true)
  }
  static func initials(_ name: String) -> String {
    name.split(separator: " ").prefix(2).compactMap { $0.first.map(String.init) }.joined().uppercased()
  }
  static func tint(_ name: String) -> (String, String) {
    let sum = name.trimmingCharacters(in: .whitespacesAndNewlines).utf16.reduce(0) { $0 + Int($1) }
    return tints[sum % tints.count]
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportInitials: View {
  let name: String
  let size: CGFloat
  let font: CGFloat
  var body: some View {
    let tint = SupportPeople.tint(name)
    Text(SupportPeople.initials(name))
      .font(.system(size: font, weight: .semibold))
      .foregroundStyle(SupportRGB(hex: tint.1)!.color)
      .frame(width: size, height: size)
      .background(SupportRGB(hex: tint.0)!.color, in: Circle())
      .accessibilityHidden(true)
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportCountBadge: View {
  @Environment(\.supportPalette) private var palette
  let count: Int
  var body: some View {
    Text(count > 99 ? "99+" : "\(count)")
      .font(.caption2.weight(.semibold))
      .monospacedDigit()
      .foregroundStyle(.white)
      .padding(.horizontal, 6)
      .frame(minWidth: 20, minHeight: 20)
      .background(palette.badge, in: Capsule())
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportChip: View {
  @Environment(\.supportPalette) private var palette
  let text: String
  var tone: Tone = .neutral
  enum Tone { case neutral, warning, success, accent }
  var body: some View {
    Text(text)
      .font(.system(size: 12, weight: .medium))
      .foregroundStyle(
        tone == .warning
          ? palette.warning : tone == .success ? palette.success : tone == .accent ? palette.fg : palette.fg2)
      .padding(.horizontal, 8)
      .frame(minHeight: 20)
      .background(
        tone == .warning ? palette.warningSoft : tone == .accent ? palette.accentSoft : palette.raised,
        in: Capsule())
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportAccentButton: View {
  @Environment(\.supportPalette) private var palette
  let title: String
  var busy = false
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      Group {
        if busy { ProgressView().tint(palette.onAccent) } else { Text(title) }
      }
      .font(SupportFont.body.weight(.semibold))
      .foregroundStyle(palette.onAccent)
      .padding(.horizontal, 18)
      .frame(minHeight: SupportStyle.control)
      .frame(maxWidth: .infinity)
      .background(palette.accent, in: RoundedRectangle(cornerRadius: SupportStyle.radius, style: .continuous))
    }
    .buttonStyle(.plain)
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportOutlineButton: View {
  @Environment(\.supportPalette) private var palette
  let title: String
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      Text(title)
        .font(SupportFont.body.weight(.semibold))
        .foregroundStyle(palette.fg)
        .padding(.horizontal, 18)
        .frame(minHeight: SupportStyle.control)
        .frame(maxWidth: .infinity)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: SupportStyle.radius, style: .continuous))
        .overlay(
          RoundedRectangle(cornerRadius: SupportStyle.radius, style: .continuous).strokeBorder(palette.strong))
    }
    .buttonStyle(.plain)
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportStateView: View {
  @Environment(\.supportPalette) private var palette
  let icon: SupportIcon
  let title: String
  let detail: String
  var danger = false
  var actionTitle: String?
  var accentAction = true
  var action: () -> Void = {}
  var body: some View {
    VStack(spacing: 12) {
      SupportIconView(icon, size: 24, stroke: 1.8)
        .foregroundStyle(danger ? palette.danger : palette.fg2)
        .frame(width: 44, height: 44)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(palette.line))
        .accessibilityHidden(true)
      VStack(spacing: 4) {
        Text(title).font(SupportFont.title).foregroundStyle(palette.fg)
        Text(detail).font(SupportFont.label).foregroundStyle(palette.muted)
      }
      .multilineTextAlignment(.center)
      if let actionTitle {
        Group {
          if accentAction {
            SupportAccentButton(title: actionTitle, action: action)
          } else {
            SupportOutlineButton(title: actionTitle, action: action)
          }
        }
        .fixedSize()
        .padding(.top, 4)
      }
    }
    .padding(.horizontal, 32)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportAttribution: View {
  @Environment(\.supportPalette) private var palette
  @Environment(\.openURL) private var openURL
  let locale: SupportLocale
  var body: some View {
    Button {
      if let url = URL(string: "https://stackshift.cloud") { openURL(url) }
    } label: {
      HStack(spacing: 6) {
        SupportMark(size: 12)
        Text(SupportCopy(locale: locale)(.poweredBy))
      }
      .font(SupportFont.meta)
      .foregroundStyle(palette.muted)
      .frame(maxWidth: .infinity, minHeight: 28)
    }
    .buttonStyle(.plain)
  }
}
