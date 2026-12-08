import SwiftUI

@available(iOS 16.0, macOS 13.0, *)
struct SupportCallPanelHeader: View {
  @Environment(\.supportPalette) private var palette
  let client: StackshiftSupportClient
  let logo: String?
  let brand: String
  let subtitle: String
  var back: (() -> Void)?
  let close: () -> Void
  let locale: SupportLocale
  var body: some View {
    let copy = SupportCallCopy(locale: locale)
    HStack(spacing: 10) {
      if let back {
        icon(.back, copy(.backToChat), back)
      } else {
        SupportRemoteImage(client: client, reference: logo) {
          Text(String(brand.prefix(1)).uppercased())
            .font(.system(size: 13, weight: .semibold)).foregroundStyle(palette.fg)
            .frame(width: 32, height: 32).background(palette.callSoft)
        }
        .frame(width: 32, height: 32)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityHidden(true)
      }
      VStack(alignment: .leading, spacing: 0) {
        Text(brand).callType(14, .semibold, line: 20).foregroundStyle(palette.fg).lineLimit(1)
        Text(subtitle).callCap().foregroundStyle(palette.muted).lineLimit(1)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .accessibilityElement(children: .combine)
      icon(.close, SupportCopy(locale: locale)(.close), close)
    }
    .padding(.top, 14).padding(.trailing, 14).padding(.bottom, 12).padding(.leading, 16)
    .overlay(alignment: .bottom) { Rectangle().fill(palette.line).frame(height: 1) }
  }
  private func icon(_ name: SupportIcon, _ label: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      SupportIconView(name, size: 18, stroke: 1.75).foregroundStyle(palette.muted)
        .frame(width: 44, height: 44).contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(label)
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportCallFooter<Content: View>: View {
  @Environment(\.supportPalette) private var palette
  var row = false
  @ViewBuilder let content: Content
  var body: some View {
    Group {
      if row {
        HStack(spacing: 12) { content }
      } else {
        VStack(spacing: 12) { content }
      }
    }
    .padding(.top, 12).padding(.horizontal, 16).padding(.bottom, 16)
    .overlay(alignment: .top) { Rectangle().fill(palette.line).frame(height: 1) }
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportCallEnded: View {
  @ObservedObject var calls: SupportCallController
  @Environment(\.supportPalette) private var palette
  let brand: String
  let locale: SupportLocale
  var body: some View {
    let copy = SupportCallCopy(locale: locale)
    let call = calls.call
    VStack(spacing: 0) {
      SupportCallPanelHeader(
        client: calls.client, logo: nil, brand: brand, subtitle: copy(.callEnded),
        back: { calls.close() }, close: { calls.close() }, locale: locale)
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          VStack(alignment: .leading, spacing: 4) {
            Text(copy(.callEnded)).callType(18, .semibold, line: 26).foregroundStyle(palette.fg)
            if let call {
              Text(copy(.endedWith, copy.duration(call.durationSeconds), people(call, copy)))
                .callType(13, line: 20).foregroundStyle(palette.muted)
            }
          }
          if let summary = calls.currentSummary, summary.status != "none" || call?.transcriptAvailable == true {
            VStack(alignment: .leading, spacing: 8) {
              Text(copy(.summary)).callType(14, .semibold, line: 22).foregroundStyle(palette.fg)
              if summary.status == "pending" {
                Text(copy(.summaryPending)).callType(14, line: 22).foregroundStyle(palette.muted)
              }
              ForEach(Array(summary.bullets.enumerated()), id: \.offset) { _, bullet in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                  Text("•").accessibilityHidden(true)
                  Text(bullet)
                }
                .callType(14, line: 22).foregroundStyle(palette.fg2)
              }
              if call?.transcriptAvailable == true {
                Button {
                  Task { await calls.showTranscript() }
                } label: {
                  Text(copy(.readTranscript)).callType(13, .medium, line: 20).foregroundStyle(palette.accentText)
                }
                .buttonStyle(.plain)
              }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(palette.line))
          }
          if calls.transcriptShown {
            SupportCallTranscriptList(segments: calls.segments, locale: locale)
          }
          HStack(spacing: 8) {
            SupportIconView(call?.recordingActive == true ? .record : .lock, size: 16, stroke: 1.75)
            Text(
              call?.recordingActive == true
                ? copy(.recordedEnded, "\(call?.recordingRetentionDays ?? 0)") : copy(.notRecordedEnded))
          }
          .callCap().foregroundStyle(palette.muted)
          VStack(alignment: .leading, spacing: 8) {
            if let rated = calls.rated {
              Text(copy(.thanks)).callType(14, .medium, line: 22).foregroundStyle(palette.fg)
                .accessibilityValue(rated ? copy(.yes) : copy(.no))
            } else {
              Text(copy(.didHelp)).callType(14, .medium, line: 22).foregroundStyle(palette.fg)
              HStack(spacing: 8) {
                SupportCallButtonStyle(title: copy(.yes)) { Task { await calls.rate(helpful: true) } }
                SupportCallButtonStyle(title: copy(.no)) { Task { await calls.rate(helpful: false) } }
              }
            }
          }
        }
        .padding(.vertical, 20).padding(.horizontal, 16)
      }
      SupportCallFooter {
        SupportCallButtonStyle(title: copy(.backToChat), primary: true) { calls.close() }
      }
    }
  }
  private func people(_ call: SupportCall, _ copy: SupportCallCopy) -> String {
    var names: [String] = []
    for participant in call.participants where participant.kind != "contact" {
      let name = participant.kind == "ai" ? copy(.assistantName, brand) : participant.displayName
      if !names.contains(name) { names.append(name) }
    }
    if names.count <= 1 { return names.first ?? brand }
    return names.dropLast().joined(separator: ", ") + " \(copy(.and)) " + names.last!
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportCallTranscriptList: View {
  @Environment(\.supportPalette) private var palette
  let segments: [SupportCallSegment]
  let locale: SupportLocale
  var body: some View {
    let copy = SupportCallCopy(locale: locale)
    VStack(alignment: .leading, spacing: 0) {
      Text(copy(.transcript)).callType(14, .semibold, line: 22).foregroundStyle(palette.fg)
        .padding(.bottom, 4)
      ForEach(segments.filter { !$0.text.isEmpty }) { segment in
        HStack(alignment: .top, spacing: 8) {
          Text(
            segment.speaker.kind == "contact"
              ? copy(.you) : segment.speaker.kind == "ai" ? copy(.assistant) : firstName(segment.speaker.displayName)
          )
          .callCap().foregroundStyle(palette.muted).padding(.top, 3).frame(width: 72, alignment: .leading)
          Text(segment.text).callType(14, line: 22).foregroundStyle(palette.fg2)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
      }
    }
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportCallDropped: View {
  @ObservedObject var calls: SupportCallController
  @Environment(\.supportPalette) private var palette
  let brand: String
  let locale: SupportLocale
  var body: some View {
    let copy = SupportCallCopy(locale: locale)
    let call = calls.call
    let person = call?.staff.map { firstName($0.displayName) } ?? copy(.assistantName, brand)
    VStack(spacing: 0) {
      SupportCallPanelHeader(
        client: calls.client, logo: nil, brand: brand, subtitle: copy(.backToChat),
        close: { calls.close() }, locale: locale)
      ScrollView {
        VStack(alignment: .leading, spacing: 10) {
          HStack(alignment: .top, spacing: 10) {
            SupportIconView(.offline, size: 18, stroke: 1.75).foregroundStyle(palette.warning)
            Text(
              "\(copy(.dropped, "\(call?.reconnect?.maxAttempts ?? call?.reconnect?.attempt ?? 1)")) \(copy(.stillHere, person))"
            )
          }
          .callType(13, line: 20).foregroundStyle(palette.fg)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(12)
          .background(palette.warningSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
          .accessibilityElement(children: .combine)
          if let summary = calls.currentSummary, !summary.bullets.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
              Text(copy(.soFar)).fontWeight(.semibold).foregroundStyle(palette.fg)
              Text(summary.bullets.joined(separator: " ")).foregroundStyle(palette.fg2)
            }
            .callType(13, line: 20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(palette.line))
          }
        }
        .padding(16)
      }
      SupportCallFooter(row: true) {
        SupportCallButtonStyle(title: copy(.callAgain)) { calls.callAgain() }
        SupportCallButtonStyle(title: copy(.reply), primary: true) { calls.close() }
      }
    }
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportCallbackScreen: View {
  @ObservedObject var calls: SupportCallController
  @Environment(\.supportPalette) private var palette
  let brand: String
  let locale: SupportLocale
  var body: some View {
    let copy = SupportCallCopy(locale: locale)
    let booked = calls.callback
    let ring = calls.availability?.ringSeconds ?? 45
    VStack(spacing: 0) {
      SupportCallPanelHeader(
        client: calls.client, logo: nil, brand: brand, subtitle: copy(.nobodyFree),
        close: { calls.close() }, locale: locale)
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          if calls.call?.callbackOffered == true {
            Text(copy(.rangTeam, brand, "\(ring)")).callType(14, line: 22).foregroundStyle(palette.fg2)
          }
          VStack(spacing: 8) {
            if calls.availability?.callback?.asap != false {
              Button {
                Task { await calls.book(nil) }
              } label: {
                option(selected: booked?.kind == "asap") {
                  Text(copy(.ringWhenFree)).callType(14, .medium, line: 22).foregroundStyle(palette.fg)
                  if let position = booked?.queuePosition ?? calls.slots?.queuePosition {
                    Text(copy(.inLine, copy.ordinal(position))).callCap().foregroundStyle(palette.muted)
                  }
                }
              }
              .buttonStyle(.plain)
              .disabled(booked != nil || calls.busy)
              .accessibilityAddTraits(booked?.kind == "asap" ? .isSelected : [])
            }
            if calls.availability?.callback?.slots != false {
              option(selected: booked?.kind == "slot") {
                Text(copy(.pickTime)).callType(14, .medium, line: 22).foregroundStyle(palette.fg)
                slots(booked, copy)
              }
            }
          }
          .accessibilityElement(children: .contain)
          if let booked {
            VStack(alignment: .leading, spacing: 6) {
              HStack(spacing: 8) {
                SupportIconView(.check, size: 16, stroke: 2).foregroundStyle(palette.success)
                Text(bookedTitle(booked, copy)).foregroundStyle(palette.fg)
              }
              .callType(14, .semibold, line: 22)
              if booked.reminderEmail {
                Text(copy(.reminderEmail)).callType(13, line: 20).foregroundStyle(palette.fg2)
              }
              Text(copy(.meanwhile)).callType(13, line: 20).foregroundStyle(palette.fg2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(palette.successSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityElement(children: .combine)
          }
        }
        .padding(16)
      }
      if booked != nil {
        SupportCallFooter {
          SupportCallButtonStyle(title: copy(.cancelCallback), busy: calls.busy) {
            Task { await calls.cancelCallback() }
          }
        }
      }
    }
  }
  private func bookedTitle(_ booked: SupportCallback, _ copy: SupportCallCopy) -> String {
    guard booked.kind == "slot" else { return copy(.bookedAsap) }
    let label =
      calls.slots?.slots.first { $0.startsAt == booked.scheduledFor }?.label
      ?? booked.scheduledFor.map { SupportCopy(locale: locale).time($0) } ?? ""
    return copy(.bookedAt, label)
  }
  @ViewBuilder private func slots(_ booked: SupportCallback?, _ copy: SupportCallCopy) -> some View {
    let values = calls.slots?.slots ?? []
    if values.isEmpty {
      Text(copy(.noSlots)).callCap().foregroundStyle(palette.muted)
    } else {
      SupportFlow(spacing: 6) {
        ForEach(values) { slot in
          let chosen = booked?.scheduledFor == slot.startsAt
          Button {
            Task { await calls.book(slot) }
          } label: {
            Text(slot.label).callType(13, .medium, line: 20)
              .foregroundStyle(chosen ? palette.onAccent : palette.fg)
              .padding(.horizontal, 10).frame(height: 32)
              .background(chosen ? palette.accent : palette.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
              .overlay {
                if !chosen {
                  RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(palette.strong)
                }
              }
          }
          .buttonStyle(.plain)
          .disabled(booked != nil || calls.busy)
          .accessibilityAddTraits(chosen ? .isSelected : [])
        }
      }
      .padding(.top, 8)
      if let timezone = calls.slots?.timezone {
        Text(copy(.slotsNote, timezone)).callCap().foregroundStyle(palette.muted).padding(.top, 4)
      }
    }
  }
  private func option<Content: View>(selected: Bool, @ViewBuilder content: () -> Content) -> some View {
    HStack(alignment: .top, spacing: 10) {
      Circle()
        .strokeBorder(selected ? palette.accentText : palette.control, lineWidth: selected ? 5 : 1)
        .frame(width: 16, height: 16).padding(.top, 3)
        .frame(width: 18)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) { content() }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(12)
    .background(selected ? palette.raised : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    .overlay(
      RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(selected ? palette.fg : palette.line))
    .contentShape(Rectangle())
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportFlow: Layout {
  var spacing: CGFloat
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let width = proposal.width ?? .infinity
    var x: CGFloat = 0
    var y: CGFloat = 0
    var line: CGFloat = 0
    var widest: CGFloat = 0
    for view in subviews {
      let size = view.sizeThatFits(.unspecified)
      if x > 0 && x + size.width > width {
        y += line + spacing
        x = 0
        line = 0
      }
      x += size.width + spacing
      line = max(line, size.height)
      widest = max(widest, x - spacing)
    }
    return CGSize(width: min(widest, width), height: y + line)
  }
  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    var x = bounds.minX
    var y = bounds.minY
    var line: CGFloat = 0
    for view in subviews {
      let size = view.sizeThatFits(.unspecified)
      if x > bounds.minX && x + size.width > bounds.maxX {
        y += line + spacing
        x = bounds.minX
        line = 0
      }
      view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
      x += size.width + spacing
      line = max(line, size.height)
    }
  }
}
