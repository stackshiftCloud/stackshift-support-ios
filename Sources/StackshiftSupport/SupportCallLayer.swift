import SwiftUI

#if canImport(UIKit)
  import UIKit
#endif

@available(iOS 16.0, macOS 13.0, *)
struct SupportCallSheet<Content: View>: View {
  @Environment(\.supportPalette) private var palette
  @ViewBuilder let content: Content
  var body: some View {
    ZStack(alignment: .bottom) {
      palette.bg.opacity(0.65).ignoresSafeArea()
      VStack(alignment: .leading, spacing: 14) { content }
        .padding(.top, 24).padding(.horizontal, 20).padding(.bottom, 40)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
          UnevenRoundedShape(topLeading: 24, topTrailing: 24, bottomLeading: 0, bottomTrailing: 0)
            .fill(palette.surface)
        )
        .overlay(alignment: .top) {
          UnevenRoundedShape(topLeading: 24, topTrailing: 24, bottomLeading: 0, bottomTrailing: 0)
            .stroke(palette.strong, lineWidth: 1)
            .mask(Rectangle().frame(height: 24).frame(maxHeight: .infinity, alignment: .top))
        }
    }
    .ignoresSafeArea(edges: .bottom)
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportCallSheetBody: View {
  @Environment(\.supportPalette) private var palette
  let icon: SupportIcon
  let tint: Color
  let soft: Color
  let title: String
  let detail: String
  var body: some View {
    SupportIconView(icon, size: 22, stroke: 1.75).foregroundStyle(tint)
      .frame(width: 48, height: 48).background(soft, in: Circle())
      .accessibilityHidden(true)
    Text(title).callType(20, .semibold, line: 28).foregroundStyle(palette.fg)
      .accessibilityAddTraits(.isHeader)
    Text(detail).callType(14, line: 22).foregroundStyle(palette.fg2)
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportCallStartCard: View {
  @ObservedObject var calls: SupportCallController
  @Environment(\.supportPalette) private var palette
  let brand: String
  let locale: SupportLocale
  var body: some View {
    let copy = SupportCallCopy(locale: locale)
    let availability = calls.availability
    ZStack(alignment: .bottom) {
      Color.black.opacity(0.5).ignoresSafeArea()
        .onTapGesture { calls.close() }
      VStack(alignment: .leading, spacing: 14) {
        Text(copy(.callTitle, brand)).callType(18, .semibold, line: 26).foregroundStyle(palette.fg)
          .accessibilityAddTraits(.isHeader)
        Text(
          availability?.answeredBy == "ai"
            ? copy(.answeredByAI, brand) : copy(.answeredByTeam, "\(availability?.ringSeconds ?? 45)")
        )
        .callType(14, line: 22).foregroundStyle(palette.fg2)
        VStack(alignment: .leading, spacing: 8) {
          info(.clock, availability?.openUntilLabel ?? copy(.openNow))
          info(.mic, copy(.micUse))
          info(
            .record,
            availability?.recording?.enabled == true ? copy(.recorded) : copy(.notRecorded))
        }
        if calls.failed {
          Text(copy(.startFailed)).callType(13, line: 20).foregroundStyle(palette.danger)
        }
        SupportCallButtonStyle(
          title: copy(.startVoice), primary: true, icon: .phone, busy: calls.busy
        ) { Task { await calls.confirmStart() } }
        SupportCallButtonStyle(title: copy(.keepChatting)) { calls.close() }
      }
      .padding(.top, 20).padding(.horizontal, 16).padding(.bottom, 16)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        UnevenRoundedShape(topLeading: 20, topTrailing: 20, bottomLeading: 0, bottomTrailing: 0)
          .fill(palette.surface).ignoresSafeArea(edges: .bottom)
      )
      .overlay(alignment: .top) {
        UnevenRoundedShape(topLeading: 20, topTrailing: 20, bottomLeading: 0, bottomTrailing: 0)
          .stroke(palette.strong, lineWidth: 1)
          .mask(Rectangle().frame(height: 20).frame(maxHeight: .infinity, alignment: .top))
      }
      .accessibilityAddTraits(.isModal)
    }
  }
  private func info(_ icon: SupportIcon, _ text: String) -> some View {
    HStack(spacing: 10) {
      SupportIconView(icon, size: 16, stroke: 1.75)
      Text(text)
    }
    .callType(13, line: 20).foregroundStyle(palette.muted)
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportCallNoticeCard: View {
  @ObservedObject var calls: SupportCallController
  @Environment(\.supportPalette) private var palette
  @Environment(\.openURL) private var openURL
  let brand: String
  let locale: SupportLocale
  var body: some View {
    let copy = SupportCallCopy(locale: locale)
    SupportCallSheet {
      switch calls.phase {
      case .recordingNotice:
        SupportCallSheetBody(
          icon: .record, tint: palette.danger, soft: palette.dangerSoft,
          title: copy(.recorded),
          detail: copy(.recordedDetail, brand, "\(calls.availability?.recording?.retentionDays ?? 0)"))
        SupportCallButtonStyle(title: copy(.continueLabel), primary: true, height: 48, busy: calls.busy) {
          Task { await calls.confirmStart() }
        }
        SupportCallButtonStyle(title: copy(.chatInstead), height: 48) { calls.close() }
      case .micBlocked:
        let app = SupportCallHost.appName
        SupportCallSheetBody(
          icon: .micOff, tint: palette.warning, soft: palette.warningSoft,
          title: copy(.micBlockedTitle, app), detail: copy(.micBlockedDetail, brand, app))
        #if canImport(UIKit)
          SupportCallButtonStyle(title: copy(.openSettings), primary: true, height: 48) {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
          }
        #endif
        SupportCallButtonStyle(title: copy(.typeInstead), height: 48) { calls.close() }
      case .activeElsewhere:
        SupportCallSheetBody(
          icon: .window, tint: palette.fg2, soft: palette.raised,
          title: copy(.elsewhereTitle), detail: copy(.elsewhereDetail, brand))
        SupportCallButtonStyle(title: copy(.moveHere), primary: true, height: 48, busy: calls.busy) {
          Task { await calls.moveHere() }
        }
        SupportCallButtonStyle(title: copy(.stayInChat), height: 48) { calls.close() }
      case .closed:
        SupportCallSheetBody(
          icon: .moon, tint: palette.fg2, soft: palette.raised, title: copy(.closedTitle),
          detail: calls.availability?.hoursLabel.map { copy(.closedHours, $0) } ?? copy(.closedDetail))
        SupportCallButtonStyle(title: copy(.chatNow), primary: true, height: 48) { calls.close() }
        if calls.availability?.callback?.slots == true || calls.availability?.callback?.asap == true {
          SupportCallButtonStyle(title: copy(.bookCall), height: 48) { Task { await calls.offerCallback() } }
        }
      case .signInRequired:
        SupportCallSheetBody(
          icon: .lock, tint: palette.fg2, soft: palette.raised, title: copy(.signInTitle),
          detail: copy(.signInDetail, brand, brand))
        SupportCallButtonStyle(title: copy(.keepChatting), primary: true, height: 48) { calls.close() }
      case .rateLimited(let minutes):
        SupportCallSheetBody(
          icon: .clock, tint: palette.fg2, soft: palette.raised,
          title: copy(.rateLimitedTitle), detail: copy(.rateLimited, copy.wait(minutes: minutes)))
        SupportCallButtonStyle(title: copy(.keepChatting), primary: true, height: 48) { calls.close() }
      default:
        SupportCallSheetBody(
          icon: .pause, tint: palette.fg2, soft: palette.raised, title: copy(.unavailableTitle),
          detail: copy(.unavailableDetail))
        SupportCallButtonStyle(title: copy(.chatNow), primary: true, height: 48) { calls.close() }
      }
    }
    .accessibilityAddTraits(.isModal)
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportCallHeaderButton: View {
  @ObservedObject var calls: SupportCallController
  @Environment(\.supportPalette) private var palette
  let conversationID: String?
  let locale: SupportLocale
  var body: some View {
    if calls.buttonVisible(conversationID), let conversationID {
      Button {
        calls.tapCall(conversationID: conversationID)
      } label: {
        SupportIconView(.phone, size: 18, stroke: 1.75).foregroundStyle(palette.fg)
          .frame(width: 44, height: 44)
          .background(palette.callSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
      }
      .buttonStyle(.plain)
      .accessibilityLabel(SupportCallCopy(locale: locale)(.startCall))
    }
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportCallStrip: View {
  @ObservedObject var calls: SupportCallController
  @Environment(\.supportPalette) private var palette
  let conversationID: String?
  let brand: String
  let locale: SupportLocale
  var body: some View {
    if calls.stripVisible, let call = calls.call, call.conversationID == conversationID {
      let copy = SupportCallCopy(locale: locale)
      let staff = call.staff
      let name = staff.map { firstName($0.displayName) } ?? copy(.assistantName, brand)
      HStack(spacing: 10) {
        if let staff {
          SupportInitials(name: staff.displayName, size: 28, font: 11)
        } else {
          Text(String(brand.prefix(1)).uppercased())
            .font(.system(size: 11, weight: .semibold)).foregroundStyle(palette.fg)
            .frame(width: 28, height: 28).background(palette.raised, in: Circle())
            .accessibilityHidden(true)
        }
        Button {
          calls.presented = true
        } label: {
          VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
              Text(copy(.onCallWith, name)).callType(13, .semibold, line: 18)
              if calls.speaking(staff?.id ?? call.ai?.id) {
                SupportCallBars(heights: [5, 10, 14, 8], color: palette.fg2)
              }
            }
            .foregroundStyle(palette.fg)
            SupportCallClock(call: call) { seconds in
              Text(copy(.tapToOpen, copy.clock(seconds))).callCap().foregroundStyle(palette.muted)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(copy(.callInProgress))
        .accessibilityValue(copy(.onCallWith, name))
        Button {
          calls.setMuted(!calls.muted)
        } label: {
          SupportIconView(calls.muted ? .micOff : .mic, size: 18, stroke: 1.75)
            .foregroundStyle(palette.fg).frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(calls.muted ? copy(.unmute) : copy(.mute))
        SupportEndButton(label: copy(.endCall), width: 44, height: 36) { Task { await calls.hangUp() } }
      }
      .padding(.vertical, 10).padding(.horizontal, 16)
      .background(palette.surface)
      .overlay(alignment: .bottom) { Rectangle().fill(palette.line).frame(height: 1) }
    }
  }
}

@available(iOS 16.0, macOS 13.0, *)
public struct SupportCallPill: View {
  @ObservedObject private var calls: SupportCallController
  @Environment(\.colorScheme) private var systemScheme
  private let locale: SupportLocale
  private let action: () -> Void
  public init(client: StackshiftSupportClient, locale: SupportLocale = .en, action: @escaping () -> Void) {
    calls = SupportCallController.shared(client)
    self.locale = locale
    self.action = action
  }
  public var body: some View {
    if calls.joined, let call = calls.call, call.live {
      let palette = SupportPalette(dark: systemScheme == .dark)
      let copy = SupportCallCopy(locale: locale)
      let brand = calls.brand ?? SupportCopy(locale: locale)(.support)
      SupportCallClock(call: call) { seconds in
        Button {
          calls.presented = true
          action()
        } label: {
          HStack(spacing: 10) {
            SupportCallBars(heights: [6, 12, 9], color: palette.fg)
            Text(brand).callType(14, .semibold, line: 22)
            Spacer(minLength: 0)
            Text(copy.clock(seconds)).callType(14, line: 22).monospacedDigit()
          }
          .foregroundStyle(palette.fg)
          .padding(.horizontal, 16)
          .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44)
          .background(palette.raised, in: Capsule())
          .overlay(Capsule().strokeBorder(palette.strong))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(copy(.returnToCall, brand, copy.duration(seconds)))
      }
    }
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportCallLayer: ViewModifier {
  @ObservedObject var calls: SupportCallController
  @Environment(\.supportPalette) private var palette
  let conversationID: String?
  let brand: String
  let locale: SupportLocale
  private var here: Bool { conversationID != nil && calls.conversationID == conversationID && calls.presented }
  private var full: Bool {
    switch calls.phase {
    case .connecting, .ai, .ringingPerson, .person, .reconnecting, .ended, .dropped, .callbackOffer,
      .callbackBooked:
      true
    default: false
    }
  }
  func body(content: Content) -> some View {
    let cover = Binding(
      get: { here && full },
      set: { shown in
        if !shown {
          if calls.call?.live == true { calls.minimise() } else { calls.close() }
        }
      })
    content
      .overlay {
        if here && !full && calls.phase != .hidden {
          if calls.phase == .start {
            SupportCallStartCard(calls: calls, brand: brand, locale: locale)
          } else {
            SupportCallNoticeCard(calls: calls, brand: brand, locale: locale)
          }
        }
      }
      .task(id: conversationID) {
        if let conversationID { await calls.prepare(conversationID: conversationID) }
      }
      .supportCallCover(isPresented: cover) {
        SupportCallScreen(calls: calls, brand: brand, locale: locale)
          .environment(\.supportPalette, palette)
          .preferredColorScheme(palette.dark ? .dark : .light)
      }
  }
}

@available(iOS 16.0, macOS 13.0, *)
extension View {
  @ViewBuilder func supportCallCover<Cover: View>(
    isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Cover
  ) -> some View {
    #if os(iOS)
      fullScreenCover(isPresented: isPresented, content: content)
    #else
      sheet(isPresented: isPresented, content: content)
    #endif
  }
}
