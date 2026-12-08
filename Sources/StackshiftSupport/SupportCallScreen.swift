import SwiftUI

@available(iOS 16.0, macOS 13.0, *)
struct SupportCallClock<Content: View>: View {
  let call: SupportCall?
  @ViewBuilder let content: (Int) -> Content
  var body: some View {
    TimelineView(.periodic(from: .now, by: 1)) { context in
      content(Self.elapsed(call, now: context.date))
    }
  }
  static func elapsed(_ call: SupportCall?, now: Date) -> Int {
    guard let call else { return 0 }
    guard call.live else { return call.durationSeconds }
    guard let start = (call.connectedAt ?? call.startedAt).flatMap(SupportCopy.date) else {
      return call.durationSeconds
    }
    return max(0, Int(now.timeIntervalSince(start)))
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportCallScreen: View {
  @ObservedObject var calls: SupportCallController
  @Environment(\.supportPalette) private var palette
  let brand: String
  let locale: SupportLocale
  var body: some View {
    let copy = SupportCallCopy(locale: locale)
    let phase = calls.phase
    VStack(spacing: 0) {
      switch phase {
      case .ended: SupportCallEnded(calls: calls, brand: brand, locale: locale)
      case .dropped: SupportCallDropped(calls: calls, brand: brand, locale: locale)
      case .callbackOffer, .callbackBooked: SupportCallbackScreen(calls: calls, brand: brand, locale: locale)
      default: live(phase, copy)
      }
    }
    .background(palette.bg.ignoresSafeArea())
    .overlay {
      if let seconds = calls.silenceSecondsLeft, phase.live {
        SupportCallSheet {
          SupportCallSheetBody(
            icon: .help, tint: palette.warning, soft: palette.warningSoft,
            title: copy(.stillThere), detail: copy(.silenceDetail, "\(seconds)"))
          SupportCallButtonStyle(title: copy(.stayOnCall), primary: true, height: 48) {
            Task { await calls.stillHere() }
          }
          SupportCallButtonStyle(title: copy(.endCall), height: 48) { Task { await calls.hangUp() } }
        }
        .accessibilityAddTraits(.isModal)
      }
    }
  }

  @ViewBuilder private func live(_ phase: SupportCallPhase, _ copy: SupportCallCopy) -> some View {
    header(phase, copy)
    switch phase {
    case .connecting: connecting(copy)
    case .reconnecting(let attempt, let max): reconnecting(attempt, max, copy)
    default:
      if phase == .ringingPerson {
        (Text(copy(.bringingPerson)).fontWeight(.semibold) + Text(" ") + Text(copy(.bringingDetail)))
          .callType(13, line: 20)
          .foregroundStyle(palette.fg)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.vertical, 10).padding(.horizontal, 12)
          .background(palette.infoSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
          .padding(.top, 12).padding(.horizontal, 16)
      }
      hero(phase, copy)
      if calls.sharing { shareBanner(copy) }
      captions(copy, paused: false)
    }
    controls(phase, copy)
  }

  private func header(_ phase: SupportCallPhase, _ copy: SupportCallCopy) -> some View {
    HStack(spacing: 0) {
      Button {
        calls.minimise()
      } label: {
        SupportIconView(.chevronDown, size: 20, stroke: 1.75)
          .foregroundStyle(palette.muted)
          .frame(width: 44, height: 44).contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(copy(.minimise))
      VStack(spacing: 0) {
        Text(brand).callType(14, .semibold, line: 22).foregroundStyle(palette.fg).lineLimit(1)
        HStack(spacing: 6) {
          Circle().fill(phase == .connecting || phase.isReconnecting ? palette.warning : palette.success)
            .frame(width: 6, height: 6)
          SupportCallClock(call: calls.call) { seconds in
            Text(status(phase, seconds, copy))
          }
        }
        .callCap().foregroundStyle(palette.muted)
      }
      .frame(maxWidth: .infinity)
      .accessibilityElement(children: .combine)
      Color.clear.frame(width: 44, height: 44)
    }
    .padding(.top, 4).padding(.horizontal, 12).padding(.bottom, 10)
    .overlay(alignment: .bottom) { Rectangle().fill(palette.line).frame(height: 1) }
  }

  private func status(_ phase: SupportCallPhase, _ seconds: Int, _ copy: SupportCallCopy) -> String {
    switch phase {
    case .connecting: return copy(.connecting)
    case .reconnecting: return copy(.reconnecting)
    default:
      if calls.sharing, let staff = calls.call?.staff {
        return "\(copy(.onCallWith, firstName(staff.displayName))) · \(copy.clock(seconds))"
      }
      return copy(.onCall, copy.clock(seconds))
    }
  }

  private func connecting(_ copy: SupportCallCopy) -> some View {
    VStack(spacing: 0) {
      VStack(spacing: 14) {
        SupportIconView(.bot, size: 26, stroke: 1.75).foregroundStyle(palette.muted)
          .frame(width: 72, height: 72).background(palette.raised, in: Circle())
          .supportRing(palette.strong)
          .accessibilityHidden(true)
        Text(copy(.connectingTo, brand)).callType(18, .semibold, line: 26).foregroundStyle(palette.fg)
        Text(copy(.audioOnly)).callType(14, line: 22).foregroundStyle(palette.muted).frame(maxWidth: 280)
      }
      .multilineTextAlignment(.center)
      .padding(24)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      microphone(copy)
    }
  }

  private func microphone(_ copy: SupportCallCopy) -> some View {
    let hearing = calls.inputLevel > 0.05
    let lit = Int((Double(calls.inputLevel) * 12).rounded())
    return VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        Text(copy(.yourMic)).callType(14, .medium, line: 22).foregroundStyle(palette.fg)
        Spacer(minLength: 0)
        if calls.devices.count > 1 {
          Menu {
            ForEach(calls.devices, id: \.id) { device in
              Button(device.label) { calls.setInputDevice(device.id) }
            }
          } label: {
            Text(copy(.change)).callType(13, line: 20).foregroundStyle(palette.accentText)
              .padding(.horizontal, 8).frame(minHeight: 32)
          }
          .menuStyle(.borderlessButton)
          .fixedSize()
        }
      }
      if let device = calls.devices.first(where: { $0.id == calls.inputDeviceID }) {
        Text(device.label).callCap().foregroundStyle(palette.muted)
      }
      HStack(spacing: 3) {
        ForEach(0..<12, id: \.self) { index in
          RoundedRectangle(cornerRadius: 2).fill(index < lit ? palette.success : palette.raised)
            .frame(height: 6)
        }
      }
      .accessibilityElement()
      .accessibilityLabel(copy(.yourMic))
      .accessibilityValue("\(Int(calls.inputLevel * 100))%")
      Text(hearing ? copy(.hearYou) : copy(.sayHello)).callCap()
        .foregroundStyle(hearing ? palette.success : palette.muted)
    }
    .padding(14)
    .background(palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(palette.line))
    .padding(.horizontal, 16).padding(.bottom, 16)
  }

  private func hero(_ phase: SupportCallPhase, _ copy: SupportCallCopy) -> some View {
    let staff = phase == .person ? calls.call?.staff : nil
    let speaker = staff ?? calls.call?.ai
    let speaking = calls.speaking(speaker?.id)
    let name = staff?.displayName ?? copy(.assistantName, brand)
    let detail = [
      speaking ? copy(.speaking) : nil,
      staff != nil && calls.call?.answeredBy == "ai" ? copy(.fromAI) : nil,
    ].compactMap { $0 }.joined(separator: " · ")
    return VStack(spacing: 8) {
      SupportCallAvatar(client: calls.client, participant: staff, size: 84, speaking: speaking)
      HStack(spacing: 8) {
        Text(name).callType(16, .semibold, line: 22).foregroundStyle(palette.fg)
        if staff == nil {
          Text(SupportCopy(locale: locale)(.ai))
            .font(.system(size: 11, weight: .medium)).foregroundStyle(palette.fg)
            .padding(.horizontal, 8).frame(height: 20)
            .background(palette.callSoft, in: Capsule())
        }
      }
      if !detail.isEmpty {
        HStack(spacing: 8) {
          if speaking { SupportCallBars(heights: [6, 12, 16, 9, 5], color: palette.fg2) }
          Text(detail)
        }
        .callCap().foregroundStyle(palette.muted)
      }
    }
    .frame(maxWidth: .infinity)
    .padding(.top, 28).padding(.horizontal, 16).padding(.bottom, 20)
    .overlay(alignment: .bottom) { Rectangle().fill(palette.line).frame(height: 1) }
    .accessibilityElement(children: .combine)
  }

  private func shareBanner(_ copy: SupportCallCopy) -> some View {
    VStack(spacing: 0) {
      HStack(spacing: 8) {
        Circle().fill(palette.success).frame(width: 6, height: 6)
        Text(copy(.sharing)).callType(13, line: 20).foregroundStyle(palette.fg)
        Spacer(minLength: 8)
        Button {
          Task { await calls.toggleShare() }
        } label: {
          Text(copy(.stopShare)).callType(13, .medium, line: 20).foregroundStyle(palette.fg)
            .padding(.horizontal, 12).frame(height: 32)
            .background(palette.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(palette.strong))
        }
        .buttonStyle(.plain)
      }
      .padding(.vertical, 10).padding(.leading, 16).padding(.trailing, 12)
      .background(palette.successSoft)
      Text(copy(.shareDetail, calls.call?.staff.map { firstName($0.displayName) } ?? brand))
        .callCap().foregroundStyle(palette.muted)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 14).padding(.horizontal, 16)
        .overlay(alignment: .bottom) { Rectangle().fill(palette.line).frame(height: 1) }
    }
  }

  private func reconnecting(_ attempt: Int, _ max: Int, _ copy: SupportCallCopy) -> some View {
    let person = calls.call?.staff.map { firstName($0.displayName) } ?? copy(.assistantName, brand)
    let detail = calls.reconnectDetail
    return VStack(spacing: 0) {
      VStack(spacing: 10) {
        SupportIconView(.wifi, size: 26, stroke: 1.75).foregroundStyle(palette.warning)
          .frame(width: 60, height: 60).background(palette.warningSoft, in: Circle())
          .accessibilityHidden(true)
        Text(reconnectTitle(detail, copy)).callType(17, .semibold, line: 24).foregroundStyle(palette.fg)
        TimelineView(.periodic(from: .now, by: 1)) { context in
          Text("\(reconnectProgress(detail, attempt, max, now: context.date, copy)) \(copy(.stillOnLine, person))")
        }
        .callType(13, line: 20).foregroundStyle(palette.muted)
        Button {
          Task { await calls.continueInChat() }
        } label: {
          HStack(spacing: 8) {
            SupportIconView(.messages, size: 18, stroke: 1.75)
            Text(copy(.continueInChat))
          }
          .callType(14, .medium, line: 22).foregroundStyle(palette.fg)
          .padding(.horizontal, 16).frame(height: 44)
          .background(palette.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
          .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(palette.strong))
        }
        .buttonStyle(.plain)
        .padding(.top, 4)
        Text(copy(.chatStays)).callCap().foregroundStyle(palette.muted)
      }
      .multilineTextAlignment(.center)
      .frame(maxWidth: .infinity)
      .padding(.top, 28).padding(.horizontal, 24).padding(.bottom, 22)
      .overlay(alignment: .bottom) { Rectangle().fill(palette.line).frame(height: 1) }
      .accessibilityElement(children: .contain)
      captions(copy, paused: true)
    }
  }

  @ViewBuilder private func captions(_ copy: SupportCallCopy, paused: Bool) -> some View {
    if calls.captions {
      ScrollViewReader { proxy in
        ScrollView {
          VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(calls.segments.enumerated()), id: \.element.id) { index, segment in
              line(segment, rank: calls.segments.count - 1 - index, copy).id(segment.id)
            }
          }
          .padding(.vertical, 10).padding(.horizontal, 20)
        }
        .opacity(paused ? 0.45 : 1)
        .onChange(of: calls.segments.last?.id) { last in
          if let last { withAnimation { proxy.scrollTo(last, anchor: .bottom) } }
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .accessibilityLabel(copy(.liveCaptions))
    } else {
      Spacer(minLength: 0)
    }
  }

  @ViewBuilder private func line(_ segment: SupportCallSegment, rank: Int, _ copy: SupportCallCopy)
    -> some View
  {
    let tone = rank == 0 ? palette.fg : rank <= 2 ? palette.fg2 : palette.muted
    VStack(alignment: .leading, spacing: 0) {
      if segment.speaker.kind == "system" {
        row(nil) { chip(segment.text, icon: nil) }
      } else if !segment.text.isEmpty {
        row(label(segment.speaker, copy)) {
          Text(segment.text).callType(14, line: 22).foregroundStyle(tone)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
      if let activity = segment.activity {
        row(nil) { chip(activity.label, icon: .check) }
      }
    }
  }

  private func row<Content: View>(_ label: String?, @ViewBuilder _ content: () -> Content) -> some View {
    HStack(alignment: .top, spacing: 8) {
      Text(label ?? "").callCap().foregroundStyle(palette.muted).padding(.top, 3)
        .frame(width: 72, alignment: .leading)
      content()
    }
    .padding(.vertical, 6)
    .accessibilityElement(children: .combine)
  }

  private func chip(_ text: String, icon: SupportIcon?) -> some View {
    HStack(spacing: 6) {
      if let icon { SupportIconView(icon, size: 13, stroke: 2) }
      Text(text).lineLimit(1)
    }
    .font(.system(size: 12, weight: .medium))
    .foregroundStyle(palette.muted)
    .padding(.horizontal, 8).frame(height: 24)
    .background(palette.inset, in: Capsule())
    .overlay(Capsule().strokeBorder(palette.line))
  }

  private func label(_ speaker: SupportCallSpeaker, _ copy: SupportCallCopy) -> String {
    switch speaker.kind {
    case "contact": copy(.you)
    case "ai": copy(.assistant)
    default: firstName(speaker.displayName)
    }
  }

  private func reconnectTitle(_ detail: SupportReconnectDetail, _ copy: SupportCallCopy) -> String {
    switch detail.reason {
    case .networkChanged: detail.network == .cellular ? copy(.mobileData) : copy(.networkChanged)
    case .lost: copy(.connectionLost)
    case nil: copy(.reconnecting)
    }
  }

  private func reconnectProgress(
    _ detail: SupportReconnectDetail, _ attempt: Int, _ max: Int, now: Date, _ copy: SupportCallCopy
  ) -> String {
    guard let deadline = detail.deadline else { return copy(.attempt, "\(attempt)", "\(max)") }
    let left = Swift.max(0, Int(deadline.timeIntervalSince(now).rounded(.up)))
    return copy(.tryingFor, "\(left)")
  }

  private func controls(_ phase: SupportCallPhase, _ copy: SupportCallCopy) -> some View {
    let reconnecting = phase.isReconnecting
    return VStack(spacing: 12) {
      HStack(spacing: 12) {
        SupportRoundButton(
          icon: calls.muted ? .micOff : .mic, label: calls.muted ? copy(.unmute) : copy(.mute),
          on: calls.muted, disabled: reconnecting
        ) { calls.setMuted(!calls.muted) }
        if calls.speakerAvailable {
          SupportRoundButton(
            icon: .speaker, label: copy(.speaker), on: calls.audioRoute == .speaker, disabled: reconnecting
          ) { Task { await calls.toggleSpeaker() } }
        }
        if phase != .connecting && calls.screenShareAllowed {
          SupportRoundButton(
            icon: .screenShare, label: calls.sharing ? copy(.stopShare) : copy(.share),
            on: calls.sharing, disabled: reconnecting
          ) { Task { await calls.toggleShare() } }
        }
        if phase != .connecting && !reconnecting {
          SupportRoundButton(
            icon: .captions, label: calls.captions ? copy(.captionsOn) : copy(.captionsOff),
            on: calls.captions
          ) { calls.captions.toggle() }
        }
        SupportEndButton(label: phase == .connecting ? copy(.cancelCall) : copy(.endCall)) {
          Task { await calls.hangUp() }
        }
      }
      if phase == .ai {
        HStack(spacing: 8) {
          SupportGhostButton(title: copy(.talkToPerson), height: 44) { Task { await calls.requestPerson() } }
          Spacer(minLength: 0)
          SupportGhostButton(title: copy(.typeInstead), height: 44) { calls.minimise() }
        }
      } else if !reconnecting {
        SupportGhostButton(title: copy(.typeInstead), height: 44) { calls.minimise() }
      }
      if phase != .connecting && calls.screenShareAllowed && !calls.sharing {
        Text(copy(.shareNote)).callCap().foregroundStyle(palette.muted).multilineTextAlignment(.center)
      }
    }
    .frame(maxWidth: .infinity)
    .padding(.top, 14).padding(.horizontal, 20)
    .overlay(alignment: .top) { Rectangle().fill(palette.line).frame(height: 1) }
  }
}

func firstName(_ name: String) -> String {
  name.split(separator: " ").first.map(String.init) ?? name
}

extension SupportCallPhase {
  var isReconnecting: Bool {
    if case .reconnecting = self { return true }
    return false
  }
}
