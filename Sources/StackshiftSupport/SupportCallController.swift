import Foundation

#if canImport(UIKit)
  import UIKit
#endif

public enum SupportCallPhase: Equatable, Sendable {
  case hidden, start, recordingNotice, micBlocked, connecting, ai, ringingPerson, person
  case reconnecting(attempt: Int, max: Int)
  case ended, dropped, callbackOffer, callbackBooked, activeElsewhere, closed, signInRequired
  case rateLimited(minutes: Int)
  case unavailable
  public var live: Bool {
    switch self {
    case .connecting, .ai, .ringingPerson, .person, .reconnecting: true
    default: false
    }
  }
}

public struct SupportReconnectDetail: Equatable, Sendable {
  public let deadline: Date?
  public let reason: SupportReconnectReason?
  public let network: SupportNetworkKind?
}

enum SupportCallNotice: Equatable {
  case start, recordingNotice, micBlocked, activeElsewhere, closed, signInRequired, unavailable
  case rateLimited(Int)
  case callbackOffer, callbackBooked
}

@MainActor public final class SupportCallController: ObservableObject {
  private static var controllers: [ObjectIdentifier: SupportCallController] = [:]
  static func shared(_ client: StackshiftSupportClient) -> SupportCallController {
    let key = ObjectIdentifier(client)
    if let existing = controllers[key] { return existing }
    let created = SupportCallController(client: client)
    controllers[key] = created
    return created
  }

  public let client: StackshiftSupportClient
  var realtime: SupportRealtimeSettings
  @Published public internal(set) var enabled = false
  @Published public internal(set) var brand: String?
  @Published public private(set) var availability: SupportCallAvailability?
  @Published public private(set) var availabilityConversationID: String?
  @Published public private(set) var call: SupportCall?
  @Published public private(set) var summary: SupportCallSummary?
  @Published var notice: SupportCallNotice?
  @Published public var presented = false
  @Published public private(set) var conversationID: String?
  @Published public private(set) var segments: [SupportCallSegment] = []
  @Published public private(set) var connection: SupportCallConnection?
  @Published public private(set) var levels: [String: Float] = [:]
  @Published public private(set) var inputLevel: Float = 0
  @Published public private(set) var muted = false
  @Published public var captions = true
  @Published public private(set) var sharing = false
  @Published public private(set) var silenceSecondsLeft: Int?
  @Published public private(set) var callback: SupportCallback?
  @Published public private(set) var slots: SupportCallbackSlots?
  @Published public private(set) var rated: Bool?
  @Published public private(set) var busy = false
  @Published public private(set) var failed = false
  @Published public private(set) var devices: [SupportAudioDevice] = []
  @Published public private(set) var inputDeviceID: String?
  @Published public private(set) var transcriptShown = false
  @Published public private(set) var audioRoute: SupportAudioRoute?
  @Published public private(set) var audioRoutes: [SupportAudioRoute] = []
  @Published private var localReconnect: SupportReconnectDetail?
  private(set) var session: (any SupportCallMediaSession)?
  private var mediaTask: Task<Void, Never>?
  private var streamTask: Task<Void, Never>?
  private var silenceTask: Task<Void, Never>?
  private var startKey: String?
  private var bookingKey: String?
  private var generation: Int?

  init(client: StackshiftSupportClient) {
    self.client = client
    realtime = SupportRealtimeSettings(connector: SupportRealtimeSettings.connector(client.transport))
  }

  public var supported: Bool { enabled && client.callMedia != nil }
  public var joined: Bool { session != nil }
  public func buttonVisible(_ conversationID: String?) -> Bool {
    guard supported, let conversationID else { return false }
    if let call, call.live, call.conversationID == conversationID { return true }
    guard availabilityConversationID == conversationID, let availability, availability.enabled
    else { return false }
    return availability.state != "paused"
  }
  public var phase: SupportCallPhase {
    if let notice {
      switch notice {
      case .start: return .start
      case .recordingNotice: return .recordingNotice
      case .micBlocked: return .micBlocked
      case .activeElsewhere: return .activeElsewhere
      case .closed: return .closed
      case .signInRequired: return .signInRequired
      case .unavailable: return .unavailable
      case .rateLimited(let minutes): return .rateLimited(minutes: minutes)
      case .callbackOffer: return .callbackOffer
      case .callbackBooked: return .callbackBooked
      }
    }
    guard let call else { return .hidden }
    if !call.live {
      if call.endedReason == "dropped" { return .dropped }
      if call.callbackOffered { return .callbackOffer }
      return .ended
    }
    if call.state == "reconnecting" || connection == .reconnecting || localReconnect != nil {
      return .reconnecting(attempt: call.reconnect?.attempt ?? 1, max: call.reconnect?.maxAttempts ?? 1)
    }
    switch call.state {
    case "ai": return .ai
    case "ringing_person": return .ringingPerson
    case "person": return .person
    default: return .connecting
    }
  }
  public var reconnectDetail: SupportReconnectDetail {
    if let localReconnect { return localReconnect }
    let server = call?.reconnect
    return SupportReconnectDetail(
      deadline: server?.deadlineAt.flatMap(SupportCopy.date),
      reason: server?.reason.flatMap(SupportReconnectReason.init(rawValue:)),
      network: nil)
  }
  public var speakerAvailable: Bool { joined && audioRoutes.count > 1 }
  public var stripVisible: Bool { joined && call?.live == true && !presented }
  public var currentSummary: SupportCallSummary? { summary ?? call?.summary }
  public func speaking(_ participantID: String?) -> Bool {
    guard let participantID else { return false }
    return (levels[participantID] ?? 0) > 0.08
  }
  public var screenShareAllowed: Bool {
    call?.screenShareAllowed == true || availability?.screenShareAllowed == true
  }

  public func prepare(conversationID: String) async {
    guard supported else { return }
    await checkGeneration()
    if let value = try? await client.callAvailability(conversationID: conversationID) {
      availability = value
      availabilityConversationID = conversationID
    }
    if call == nil, let active = try? await client.activeCall(), active.live { apply(active) }
    if callback == nil, let waiting = try? await client.activeCallback(), waiting.waiting {
      callback = waiting
    }
  }

  public func tapCall(conversationID: String) {
    failed = false
    if let call, call.live {
      if !joined { notice = .activeElsewhere }
      self.conversationID = call.conversationID
      presented = true
      return
    }
    self.conversationID = conversationID
    if call != nil { resetCall() }
    if let callback, callback.waiting, callback.conversationID == conversationID {
      notice = .callbackBooked
    } else {
      switch availability?.state {
      case "closed": notice = .closed
      case "sign_in_required": notice = .signInRequired
      case "rate_limited": notice = .rateLimited(Self.minutes(availability?.retryAfterSeconds))
      case "open": notice = .start
      default: notice = .unavailable
      }
    }
    presented = true
  }

  public func confirmStart() async {
    if availability?.recording?.enabled == true, notice == .start {
      notice = .recordingNotice
      return
    }
    await begin(recordingAccepted: availability?.recording?.enabled == true)
  }

  func begin(recordingAccepted: Bool) async {
    guard let conversationID, !busy else { return }
    busy = true
    defer { busy = false }
    failed = false
    let key = startKey ?? UUID().uuidString
    startKey = key
    do {
      let created = try await client.startCall(
        conversationID: conversationID, recordingAccepted: recordingAccepted, idempotencyKey: key)
      startKey = nil
      notice = nil
      segments = []
      summary = nil
      rated = nil
      apply(created)
      try await join(created.id, move: false)
    } catch {
      await handle(error)
    }
  }

  public func open(callID: String) async -> String? {
    guard supported else { return nil }
    defer { client.callRequests.consume(callID) }
    do {
      let value = try await client.call(id: callID)
      resetCall()
      apply(value)
      conversationID = value.conversationID
      presented = true
      guard value.live else { return value.conversationID }
      busy = true
      defer { busy = false }
      try await join(callID, move: false)
      return value.conversationID
    } catch {
      await handle(error)
      return call?.conversationID
    }
  }

  public func moveHere() async {
    guard let call, !busy else { return }
    busy = true
    defer { busy = false }
    do {
      notice = nil
      try await join(call.id, move: true)
    } catch {
      await handle(error)
    }
  }

  func join(_ callID: String, move: Bool) async throws {
    let joined =
      move
      ? try await client.moveCallHere(id: callID)
      : try await client.joinCall(id: callID, deviceLabel: Self.deviceLabel)
    apply(joined.call)
    guard let engine = client.callMedia, let api = await client.callMediaAPI() else {
      throw SupportError.sessionRequired
    }
    do {
      let started = try await engine.start(
        join: joined.media,
        options: SupportCallMediaOptions(callId: callID, api: api, inputDeviceId: inputDeviceID))
      attach(started, callID: callID)
    } catch {
      _ = try? await client.endCall(id: callID, reason: .switchedToChat)
      resetCall()
      notice = .unavailable
    }
  }

  func attach(_ started: any SupportCallMediaSession, callID: String) {
    session = started
    connection = .connecting
    devices = started.inputDevices()
    if inputDeviceID == nil { inputDeviceID = devices.first?.id }
    started.setMuted(muted)
    Task { [weak self] in
      let routes = await started.audioRoutes()
      guard let self, self.session === started, self.audioRoutes.isEmpty else { return }
      self.audioRoutes = routes
    }
    mediaTask?.cancel()
    mediaTask = Task { [weak self] in
      for await event in started.events {
        guard let self, !Task.isCancelled else { return }
        await self.media(event)
      }
    }
    openStream(callID)
  }

  func media(_ event: SupportCallMediaEvent) async {
    switch event {
    case .connection(let value):
      connection = value
      if value == .connected { localReconnect = nil }
      if value == .failed, let call, call.live, call.state != "reconnecting" {
        await refreshActive()
      }
    case .micPermission(let value):
      guard value != .granted else { return }
      Task { await micBlocked() }
    case .levels(let value): levels = value
    case .inputLevel(let value): inputLevel = value
    case .shareEnded: sharing = false
    case .audioRoute(let current, let available):
      audioRoute = current
      audioRoutes = available
    case .reconnecting(let deadlineAt, let reason, let network):
      localReconnect = SupportReconnectDetail(deadline: deadlineAt, reason: reason, network: network)
    }
  }

  func micBlocked() async {
    let id = call?.id
    await leaveMedia()
    if let id { _ = try? await client.endCall(id: id, reason: .switchedToChat) }
    resetCall()
    notice = .micBlocked
    presented = true
  }

  public func receive(_ event: String, _ payload: Data) {
    let decoder = JSONDecoder()
    switch event {
    case "call.updated", "call.ended":
      guard let value = try? decoder.decode(SupportCall.self, from: payload) else { return }
      guard call == nil || call?.id == value.id else { return }
      if call == nil && !value.live { return }
      apply(value)
    case "call.moved":
      guard let value = try? decoder.decode(SupportCallMoved.self, from: payload),
        value.callID == call?.id
      else { return }
      Task { await leaveMedia() }
      presented = false
    case "call.summary":
      guard let value = try? decoder.decode(SupportCallSummaryEvent.self, from: payload),
        value.callID == call?.id
      else { return }
      summary = value.summary
    case "callback.updated":
      guard let value = try? decoder.decode(SupportCallback.self, from: payload) else { return }
      callback = value.waiting ? value : nil
      if !value.waiting, notice == .callbackBooked { notice = nil }
    case "call.transcript":
      guard let value = try? decoder.decode(SupportCallSegment.self, from: payload),
        value.callID == call?.id
      else { return }
      upsert(value)
    case "call.silence_warning":
      guard let value = try? decoder.decode(SupportSilenceWarning.self, from: payload),
        value.callID == call?.id
      else { return }
      warnSilence(value.secondsLeft)
    default: break
    }
  }

  func apply(_ value: SupportCall) {
    let wasJoined = joined
    call = value
    if conversationID == nil { conversationID = value.conversationID }
    if value.summary?.status == "ready" || summary == nil { summary = value.summary }
    if !value.screenShareActive && sharing && value.state == "ended" { sharing = false }
    if value.state != "reconnecting" && connection != .reconnecting { localReconnect = nil }
    if value.live {
      if let session { Task { await session.syncTracks() } }
      return
    }
    silenceTask?.cancel()
    silenceSecondsLeft = nil
    Task { await leaveMedia() }
    if value.endedReason == "moved" {
      presented = false
    } else if wasJoined {
      presented = true
    }
  }

  func upsert(_ segment: SupportCallSegment) {
    if let index = segments.firstIndex(where: { $0.id == segment.id }) {
      segments[index] = segment
    } else {
      segments.append(segment)
      segments.sort { $0.startedMs < $1.startedMs }
    }
    if segment.final, segment.speaker.kind != "contact", captions {
      SupportAnnouncer.announce(segment.text)
    }
  }

  func warnSilence(_ seconds: Int) {
    silenceTask?.cancel()
    silenceSecondsLeft = max(0, seconds)
    silenceTask = Task { [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(for: .seconds(1))
        guard let self, !Task.isCancelled, let left = self.silenceSecondsLeft, left > 0 else { return }
        self.silenceSecondsLeft = left - 1
      }
    }
  }

  public func stillHere() async {
    guard let call else { return }
    silenceTask?.cancel()
    silenceSecondsLeft = nil
    try? await client.stillHere(callID: call.id)
  }

  public func requestPerson() async {
    guard let call, !busy else { return }
    busy = true
    defer { busy = false }
    if let value = try? await client.requestPerson(callID: call.id) { apply(value) }
  }

  public func hangUp() async {
    guard let call else { return }
    silenceTask?.cancel()
    silenceSecondsLeft = nil
    do {
      apply(try await client.endCall(id: call.id, reason: .callerHangup))
    } catch {
      await leaveMedia()
      await handle(error)
    }
  }

  public func continueInChat() async {
    guard let call else { return }
    _ = try? await client.endCall(id: call.id, reason: .switchedToChat)
    await leaveMedia()
    resetCall()
    presented = false
  }

  public func setMuted(_ value: Bool) {
    muted = value
    session?.setMuted(value)
  }

  public func setInputDevice(_ id: String) {
    inputDeviceID = id
    session?.setInputDevice(id)
  }

  public func toggleSpeaker() async {
    guard let session else { return }
    let target: SupportAudioRoute? =
      audioRoute == .speaker
      ? [SupportAudioRoute.wired, .bluetooth, .receiver].first { audioRoutes.contains($0) }
      : .speaker
    guard let target, audioRoutes.contains(target) else { return }
    if (try? await session.setAudioRoute(target)) != nil, self.session === session {
      audioRoute = target
    }
  }

  public func toggleShare() async {
    guard let session else { return }
    if sharing {
      session.stopScreenShare()
      sharing = false
      return
    }
    do {
      try await session.startScreenShare()
      sharing = true
    } catch {
      sharing = false
    }
  }

  public func rate(helpful: Bool) async {
    guard let call, rated == nil else { return }
    rated = helpful
    do { try await client.rateCall(id: call.id, helpful: helpful) } catch { rated = nil }
  }

  public func showTranscript() async {
    guard let call else { return }
    transcriptShown = true
    if let values = try? await client.callTranscript(id: call.id) { segments = values }
  }

  public func offerCallback() async {
    notice = .callbackOffer
    if let call { conversationID = call.conversationID }
    slots = try? await client.callbackSlots(date: Self.today())
  }

  public func book(_ slot: SupportCallbackSlot?) async {
    guard let target = conversationID ?? call?.conversationID, !busy else { return }
    busy = true
    defer { busy = false }
    let key = bookingKey ?? UUID().uuidString
    bookingKey = key
    do {
      callback = try await client.bookCallback(
        conversationID: target, scheduledFor: slot?.startsAt, idempotencyKey: key)
      bookingKey = nil
      notice = .callbackBooked
    } catch {
      await handle(error)
    }
  }

  public func cancelCallback() async {
    guard let callback, !busy else { return }
    busy = true
    defer { busy = false }
    do {
      try await client.cancelCallback(id: callback.id)
      self.callback = nil
      notice = nil
      presented = false
    } catch {
      failed = true
    }
  }

  public func minimise() { presented = false }

  public func close() {
    presented = false
    if call?.live != true {
      resetCall()
    } else {
      notice = nil
    }
  }

  public func callAgain() {
    let target = call?.conversationID ?? conversationID
    resetCall()
    conversationID = target
    notice = .start
  }

  public func refreshActive() async {
    guard supported else { return }
    await checkGeneration()
    if let current = call {
      if let value = try? await client.call(id: current.id) { apply(value) }
    } else if let active = try? await client.activeCall(), active.live {
      apply(active)
    }
  }

  func handle(_ error: Error) async {
    guard let failure = error as? SupportCallError else {
      failed = true
      return
    }
    switch failure.code {
    case "calls_unavailable":
      notice = failure.reason == "closed" ? .closed : .unavailable
      if failure.reason == "paused", let conversationID { await prepare(conversationID: conversationID) }
    case "sign_in_required": notice = .signInRequired
    case "call_rate_limited": notice = .rateLimited(Self.minutes(failure.retryAfterSeconds))
    case "plan_upgrade_required": notice = .unavailable
    case "call_active_elsewhere":
      if let id = failure.callID, let value = try? await client.call(id: id) {
        call = value
        conversationID = value.conversationID
      }
      notice = .activeElsewhere
    case "call_not_active":
      if let current = call, let value = try? await client.call(id: current.id) {
        apply(value)
      } else {
        resetCall()
        presented = false
      }
    default: failed = true
    }
  }

  func leaveMedia() async {
    streamTask?.cancel()
    streamTask = nil
    mediaTask?.cancel()
    mediaTask = nil
    let active = session
    session = nil
    connection = nil
    levels = [:]
    inputLevel = 0
    sharing = false
    audioRoute = nil
    audioRoutes = []
    localReconnect = nil
    if let active { await active.leave() }
  }

  func resetCall() {
    call = nil
    summary = nil
    notice = nil
    segments = []
    rated = nil
    transcriptShown = false
    silenceTask?.cancel()
    silenceSecondsLeft = nil
    failed = false
    startKey = nil
  }

  private func checkGeneration() async {
    let current = await client.sessionGeneration()
    defer { generation = current }
    guard let generation, generation != current else { return }
    await leaveMedia()
    resetCall()
    callback = nil
    availability = nil
    availabilityConversationID = nil
    presented = false
  }

  private func openStream(_ callID: String) {
    streamTask?.cancel()
    streamTask = Task { [weak self] in
      var attempt = 0
      while !Task.isCancelled {
        guard let self, self.call?.id == callID, self.call?.live == true, self.joined else { return }
        let opened = await self.stream(callID)
        guard !Task.isCancelled else { return }
        if opened { attempt = 0 }
        if let values = try? await self.client.callTranscript(id: callID) { self.segments = values }
        attempt += 1
        try? await Task.sleep(for: self.realtime.backoff(attempt))
      }
    }
  }

  private func stream(_ callID: String) async -> Bool {
    guard let start = await client.callEventRequest(callID: callID) else { return false }
    var opened = false
    do {
      let connection = try await realtime.connector(start.request)
      if [401, 403].contains(connection.status) {
        _ = await client.recoverStream(start.access)
        return false
      }
      guard (200..<300).contains(connection.status) else { return false }
      opened = true
      var parser = SupportEventParser()
      for try await chunk in connection.chunks {
        for frame in parser.feed(chunk) {
          guard !Task.isCancelled else { return opened }
          if let (event, payload) = SupportRealtimeAction.callPayload(frame.event, frame.data) {
            receive(event, payload)
          }
        }
      }
    } catch {}
    return opened
  }

  static func minutes(_ seconds: Int?) -> Int { max(1, Int((Double(seconds ?? 60) / 60).rounded(.up))) }

  static func today() -> String {
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.string(from: Date())
  }

  static var deviceLabel: String {
    #if canImport(UIKit)
      UIDevice.current.model
    #else
      Host.current().localizedName ?? "Mac"
    #endif
  }
}

enum SupportAnnouncer {
  @MainActor static func announce(_ text: String) {
    #if canImport(UIKit)
      UIAccessibility.post(notification: .announcement, argument: text)
    #endif
  }
}

extension SupportMessengerStore {
  public var calls: SupportCallController { SupportCallController.shared(client) }
}
