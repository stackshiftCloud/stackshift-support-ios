import SwiftUI

extension SupportPalette {
  var dangerSolid: Color { SupportRGB(hex: "#d6334d")!.color }
  var successSoft: Color {
    dark
      ? SupportRGB(red: 52 / 255, green: 211 / 255, blue: 153 / 255, alpha: 0.12).color
      : SupportRGB(red: 15 / 255, green: 115 / 255, blue: 82 / 255, alpha: 0.12).color
  }
  var dangerSoft: Color {
    dark
      ? SupportRGB(red: 248 / 255, green: 113 / 255, blue: 113 / 255, alpha: 0.12).color
      : SupportRGB(red: 201 / 255, green: 42 / 255, blue: 67 / 255, alpha: 0.12).color
  }
  var infoSoft: Color { SupportRGB(hex: dark ? "#172438" : "#e6effd")!.color }
  var inset: Color { SupportRGB(hex: dark ? "#161619" : "#f0f0f3")!.color }
  var control: Color { SupportRGB(hex: dark ? "#6b6b75" : "#9b9aa6")!.color }
  var callSoft: Color { raised }
}

@available(iOS 16.0, macOS 13.0, *)
extension View {
  func callType(_ size: CGFloat, _ weight: Font.Weight = .regular, line: CGFloat) -> some View {
    font(.system(size: size, weight: weight)).lineSpacing(max(0, line - size * 1.2))
  }
  func callCap() -> some View { callType(12, .medium, line: 16) }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportCallBars: View {
  let heights: [CGFloat]
  let color: Color
  var body: some View {
    HStack(spacing: 2) {
      ForEach(Array(heights.enumerated()), id: \.offset) { _, height in
        RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 3, height: height)
      }
    }
    .frame(height: 16)
    .accessibilityHidden(true)
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportRoundButton: View {
  @Environment(\.supportPalette) private var palette
  let icon: SupportIcon
  let label: String
  var on = false
  var disabled = false
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      SupportIconView(icon, size: 20, stroke: 1.75)
        .foregroundStyle(on ? palette.bg : palette.fg)
        .frame(width: 48, height: 48)
        .background(on ? palette.fg : palette.raised, in: Circle())
        .overlay(Circle().strokeBorder(on ? palette.fg : palette.strong))
    }
    .buttonStyle(.plain)
    .disabled(disabled)
    .opacity(disabled ? 0.4 : 1)
    .accessibilityLabel(label)
    .accessibilityAddTraits(on ? .isSelected : [])
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportEndButton: View {
  @Environment(\.supportPalette) private var palette
  let label: String
  var width: CGFloat = 48
  var height: CGFloat = 48
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      SupportIconView(.callEnd, size: width < 48 ? 18 : 22, stroke: 2)
        .foregroundStyle(.white)
        .frame(width: width, height: height)
        .background(palette.dangerSolid, in: Capsule())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(label)
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportCallButtonStyle: View {
  @Environment(\.supportPalette) private var palette
  let title: String
  var primary = false
  var height: CGFloat = 44
  var icon: SupportIcon?
  var busy = false
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      HStack(spacing: 8) {
        if busy {
          ProgressView().tint(primary ? palette.onAccent : palette.fg)
        } else {
          if let icon { SupportIconView(icon, size: 18, stroke: 1.75) }
          Text(title)
        }
      }
      .callType(14, .medium, line: 22)
      .foregroundStyle(primary ? palette.onAccent : palette.fg)
      .padding(.horizontal, 16)
      .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
      .background(
        primary ? palette.accent : palette.raised,
        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
      )
      .overlay {
        if !primary {
          RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(palette.strong)
        }
      }
    }
    .buttonStyle(.plain)
    .disabled(busy)
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportGhostButton: View {
  @Environment(\.supportPalette) private var palette
  let title: String
  var height: CGFloat = 32
  var color: Color?
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      Text(title)
        .callType(13, line: 20)
        .foregroundStyle(color ?? palette.muted)
        .padding(.horizontal, height >= 44 ? 12 : 8)
        .frame(minHeight: height)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportCallAvatar: View {
  @Environment(\.supportPalette) private var palette
  let client: StackshiftSupportClient
  let participant: SupportCallParticipant?
  let size: CGFloat
  let speaking: Bool
  var body: some View {
    Group {
      if let participant, participant.kind == "staff" {
        SupportRemoteImage(client: client, reference: participant.avatarURL) {
          SupportInitials(name: participant.displayName, size: size, font: size * 0.31)
        }
      } else {
        SupportIconView(.bot, size: size * 0.31, stroke: 1.75)
          .foregroundStyle(palette.fg)
          .frame(width: size, height: size)
          .background(palette.callSoft)
      }
    }
    .frame(width: size, height: size)
    .clipShape(Circle())
    .supportRing(speaking ? SupportRGB(red: 1, green: 1, blue: 1, alpha: 0.5).color : .clear)
    .accessibilityHidden(true)
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportRing: ViewModifier {
  @Environment(\.supportPalette) private var palette
  let color: Color
  func body(content: Content) -> some View {
    content
      .padding(4).background(palette.bg, in: Circle())
      .padding(2).background(color, in: Circle())
      .padding(-6)
  }
}

@available(iOS 16.0, macOS 13.0, *)
extension View {
  func supportRing(_ color: Color) -> some View { modifier(SupportRing(color: color)) }
}

enum SupportCallHost {
  static var appName: String {
    let info = Bundle.main.infoDictionary
    return info?["CFBundleDisplayName"] as? String ?? info?["CFBundleName"] as? String ?? ""
  }
}
