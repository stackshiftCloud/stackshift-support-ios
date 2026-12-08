#if os(iOS)
  import AVFoundation
  import Network
  import ReplayKit
  import UIKit
  import WebRTC

  public enum CallMedia {
    @MainActor
    public static func start(join: CallMediaJoin, options: CallMediaOptions = CallMediaOptions())
      async throws -> CallMediaSession
    {
      let configured = SupportCalls.shared.api
      guard let api = options.api.map({ CallsAPI(api: $0, fallback: configured?.auth) }) ?? configured else {
        throw CallMediaError.notConfigured
      }
      let payload = try MediaPayload.parse(join, callID: options.callID)
      let session = CallMediaSession(api: api, payload: payload, payloadData: join.payload, options: options)
      try await session.begin()
      return session
    }
  }

  @MainActor
  public final class CallMediaSession {
    public let callID: String
    public let participantID: String
    public var onEvent: ((CallMediaEvent) -> Void)?

    static let factory: RTCPeerConnectionFactory = {
      RTCInitializeSSL()
      return RTCPeerConnectionFactory(
        encoderFactory: RTCDefaultVideoEncoderFactory(),
        decoderFactory: RTCDefaultVideoDecoderFactory())
    }()

    private let api: CallsAPI
    private let payload: MediaPayload
    private let payloadData: Data
    private let options: CallMediaOptions
    private let monitor = NWPathMonitor()
    private var machine: CallConnectionMachine
    private var peer: RTCPeerConnection?
    private var proxy: PeerProxy?
    private var audioSource: RTCAudioSource?
    private var audioTrack: RTCAudioTrack?
    private var screen: ScreenShare?
    private var sessionID: String?
    private var remoteTracks: [String: RemoteTrackInfo] = [:]
    private var listeners: [UUID: AsyncStream<CallMediaEvent>.Continuation] = [:]
    private var muted = false
    private var ended = false
    private var everConnected = false
    private var rebuilding = false
    private var rebuildQueued = false
    private var pulling = false
    private var pullQueued = false
    private var pullRetries = 0
    private var pullRetry: Task<Void, Never>?
    private var loop: Task<Void, Never>?
    private var pending: [Task<Void, Never>] = []
    private var pathSignature: String?
    private var network = "other"
    private var lastState: CallConnectionState?
    private var lastLevels: [String: Double] = [:]
    private var lastInput: Double = -1
    private var lastDigest = CallStatsDigest()
    private var lastUpload = Date()
    private var routeObserver: NSObjectProtocol?
    private var networkChangedPending = false
    private var lastRoute: (CallAudioRoute, [CallAudioRoute])?

    init(api: CallsAPI, payload: MediaPayload, payloadData: Data, options: CallMediaOptions) {
      self.api = api
      self.payload = payload
      self.payloadData = payloadData
      self.options = options
      self.callID = payload.callID.lowercased()
      self.participantID = payload.participantID
      self.machine = CallConnectionMachine(
        window: payload.reconnectSeconds, startedAt: Self.now())
    }

    static func now() -> TimeInterval { ProcessInfo.processInfo.systemUptime }

    public func events() -> AsyncStream<CallMediaEvent> {
      let id = UUID()
      return AsyncStream { continuation in
        listeners[id] = continuation
        if let lastState { continuation.yield(.connection(lastState)) }
        continuation.onTermination = { _ in
          Task { @MainActor [weak self] in self?.listeners.removeValue(forKey: id) }
        }
      }
    }

    func emit(_ event: CallMediaEvent) {
      if case .connection(let state) = event {
        guard state != lastState else { return }
        lastState = state
      }
      onEvent?(event)
      for listener in listeners.values { listener.yield(event) }
    }

    public var listenOnly: Bool { options.listenOnly }

    func begin() async throws {
      if !options.listenOnly {
        let permission = await Self.microphonePermission()
        emit(.micPermission(permission))
        switch permission {
        case .denied: throw CallMediaError.micDenied
        case .unavailable: throw CallMediaError.micUnavailable
        case .granted: break
        }
      }
      SupportCalls.shared.attach(self)
      guard !options.listenOnly else {
        try await establish()
        return
      }
      let constraints = RTCMediaConstraints(
        mandatoryConstraints: nil,
        optionalConstraints: [
          "googEchoCancellation": "true", "googNoiseSuppression": "true",
          "googAutoGainControl": "true", "googHighpassFilter": "true",
        ])
      let source = Self.factory.audioSource(with: constraints)
      audioSource = source
      audioTrack = Self.factory.audioTrack(with: source, trackId: "mic")
      if let device = options.inputDeviceID { try? setInputDevice(device) }
      try await establish()
    }

    private func establish() async throws {
      emit(.connection(.connecting))
      startRouteWatch()
      startMonitor()
      startLoop()
      do {
        try await connect()
      } catch CallMediaError.http(let status, let code) where (400..<500).contains(status) {
        await shutdown()
        throw CallMediaError.http(status, code)
      } catch {
        run(machine.rebuildFailed(at: Self.now()))
      }
    }

    public func syncTracks() async {
      await pull()
    }

    public func setMuted(_ value: Bool) {
      setMuted(value, fromSystem: false)
    }

    func setMuted(_ value: Bool, fromSystem: Bool) {
      muted = value
      audioTrack?.isEnabled = !value
      if !fromSystem { SupportCalls.shared.systemMuteChanged(callID: callID, muted: value) }
    }

    public var isMuted: Bool { muted }

    public var connectionState: CallConnectionState { lastState ?? .connecting }

    public func inputDevices() -> [CallInputDevice] {
      (AVAudioSession.sharedInstance().availableInputs ?? []).map {
        CallInputDevice(id: $0.uid, label: $0.portName)
      }
    }

    public func setInputDevice(_ id: String) throws {
      let audio = AVAudioSession.sharedInstance()
      guard let port = audio.availableInputs?.first(where: { $0.uid == id }) else {
        throw CallMediaError.unknownInputDevice
      }
      try audio.setPreferredInput(port)
    }

    public func audioRoutes() -> [CallAudioRoute] {
      let route = AVAudioSession.sharedInstance().currentRoute
      return CallAudioRoutes.available(
        inputs: (AVAudioSession.sharedInstance().availableInputs ?? []).map(\.portType.rawValue)
          + route.inputs.map(\.portType.rawValue),
        outputs: route.outputs.map(\.portType.rawValue),
        hasReceiver: UIDevice.current.userInterfaceIdiom == .phone)
    }

    public func currentAudioRoute() -> CallAudioRoute {
      CallAudioRoutes.route(
        forOutput: AVAudioSession.sharedInstance().currentRoute.outputs.first?.portType.rawValue ?? "Receiver")
    }

    public func audioRouteEvent() -> CallMediaEvent {
      .audioRoute(current: currentAudioRoute(), available: audioRoutes())
    }

    public func setAudioRoute(_ route: CallAudioRoute) throws {
      let audio = AVAudioSession.sharedInstance()
      let rtc = RTCAudioSession.sharedInstance()
      rtc.lockForConfiguration()
      defer { rtc.unlockForConfiguration() }
      let inputs = audio.availableInputs ?? []
      switch route {
      case .speaker:
        try rtc.overrideOutputAudioPort(.speaker)
      case .receiver:
        try rtc.overrideOutputAudioPort(.none)
        if let mic = inputs.first(where: { $0.portType == .builtInMic }) { try rtc.setPreferredInput(mic) }
      case .bluetooth:
        try rtc.overrideOutputAudioPort(.none)
        guard let port = inputs.first(where: { $0.portType == .bluetoothHFP }) else {
          throw CallMediaError.unknownInputDevice
        }
        try rtc.setPreferredInput(port)
      case .wired:
        try rtc.overrideOutputAudioPort(.none)
        if let port = inputs.first(where: { $0.portType == .headsetMic || $0.portType == .usbAudio }) {
          try rtc.setPreferredInput(port)
        }
      }
      emitRoute()
    }

    private func startRouteWatch() {
      routeObserver = NotificationCenter.default.addObserver(
        forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
      ) { [weak self] _ in
        MainActor.assumeIsolated { self?.emitRoute() }
      }
      emitRoute()
    }

    private func emitRoute() {
      guard !ended else { return }
      let current = currentAudioRoute()
      let available = audioRoutes()
      if let lastRoute, lastRoute.0 == current, lastRoute.1 == available { return }
      lastRoute = (current, available)
      emit(.audioRoute(current: current, available: available))
    }

    public func startScreenShare() async throws {
      guard !ended else { throw CallMediaError.left }
      guard !options.listenOnly else { throw CallMediaError.screenShareUnavailable }
      guard screen == nil else { throw CallMediaError.screenShareActive }
      let share = ScreenShare(factory: Self.factory) { [weak self] in
        Task { @MainActor in await self?.screenStoppedBySystem() }
      }
      try await share.start()
      screen = share
      do {
        guard let peer else { throw CallMediaError.negotiationFailed }
        try await publishScreen(on: peer, share: share)
      } catch {
        screen = nil
        share.stop()
        throw error
      }
    }

    public func stopScreenShare() async {
      guard let share = screen else { return }
      screen = nil
      share.stop()
      share.transceiver?.sender.track = nil
      if let mid = share.mid {
        _ = try? await api.send(
          "PUT", path("media/close"), body: ["session_id": sessionID ?? "", "mids": [mid]])
      }
    }

    public func leave() async {
      guard !ended else { return }
      await uploadStats(final: true)
      await shutdown()
    }

    private func shutdown() async {
      ended = true
      machine.left()
      monitor.cancel()
      routeObserver.map(NotificationCenter.default.removeObserver)
      routeObserver = nil
      loop?.cancel()
      pending.forEach { $0.cancel() }
      pending.removeAll()
      pullRetry?.cancel()
      pullRetry = nil
      if let share = screen {
        screen = nil
        share.stop()
      }
      closePeer()
      audioTrack?.isEnabled = false
      audioTrack = nil
      audioSource = nil
      SupportCalls.shared.detach(self)
      for listener in listeners.values { listener.finish() }
      listeners.removeAll()
    }

    func endedBySystem() async {
      await leave()
    }

    private func path(_ suffix: String) -> String {
      "/calls/\(CallsAPI.segment(callID))/\(suffix)"
    }

    private func makePeer(iceServers: [ICEServerSpec]) throws -> RTCPeerConnection {
      let config = RTCConfiguration()
      config.iceServers = iceServers.map {
        RTCIceServer(urlStrings: $0.urls, username: $0.username, credential: $0.credential)
      }
      config.sdpSemantics = .unifiedPlan
      config.bundlePolicy = .maxBundle
      config.rtcpMuxPolicy = .require
      config.continualGatheringPolicy = .gatherContinually
      config.tcpCandidatePolicy = .enabled
      let proxy = PeerProxy()
      guard
        let peer = Self.factory.peerConnection(
          with: config, constraints: RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil),
          delegate: proxy)
      else { throw CallMediaError.negotiationFailed }
      proxy.onIce = { [weak self, weak peer] state in
        Task { @MainActor in
          guard let self, let peer, peer === self.peer else { return }
          self.iceChanged(state)
        }
      }
      self.proxy = proxy
      return peer
    }

    private func closePeer() {
      proxy?.onIce = nil
      peer?.close()
      peer = nil
      proxy = nil
    }

    private func connect() async throws {
      guard !ended else { throw CallMediaError.left }
      closePeer()
      remoteTracks = [:]
      pullRetries = 0
      let payloadObject = (try? JSONSerialization.jsonObject(with: payloadData)) ?? [:]
      let session = try await api.decode(
        MediaSessionResponse.self, "POST", path("media/session"), body: ["payload": payloadObject])
      sessionID = session.sessionID
      let peer = try makePeer(iceServers: session.iceServers)
      self.peer = peer
      let initValue = RTCRtpTransceiverInit()
      initValue.direction = .sendOnly
      if let audioTrack {
        guard let audio = peer.addTransceiver(with: audioTrack, init: initValue) else {
          throw CallMediaError.negotiationFailed
        }
        Self.limit(audio.sender, bitrate: payload.maxAudioBitrate, fps: nil)
        try await publish(peer, tracks: { [["mid": audio.mid, "source": "mic"]] })
      }
      if let share = screen { try await publishScreen(on: peer, share: share) }
      await pull()
    }

    private func publish(_ peer: RTCPeerConnection, tracks: () -> [[String: Any]]) async throws {
      let offer = OpusSDP.tune(try await peer.makeOffer(), maxAverageBitrate: payload.maxAudioBitrate)
      try await peer.applyLocal(RTCSessionDescription(type: .offer, sdp: offer))
      let response = try await api.decode(
        PublishResponse.self, "POST", path("media/publish"),
        body: ["session_id": sessionID ?? "", "offer_sdp": offer, "tracks": tracks()])
      guard peer === self.peer else { throw CallMediaError.negotiationFailed }
      try await peer.applyRemote(
        RTCSessionDescription(
          type: .answer, sdp: OpusSDP.tune(response.answerSDP, maxAverageBitrate: payload.maxAudioBitrate)))
    }

    private func restartIce() async throws {
      guard let peer, sessionID != nil else { return try await connect() }
      peer.restartIce()
      try await publish(peer, tracks: { [] })
    }

    private func publishScreen(on peer: RTCPeerConnection, share: ScreenShare) async throws {
      guard let track = share.track else { throw CallMediaError.screenShareUnavailable }
      let initValue = RTCRtpTransceiverInit()
      initValue.direction = .sendOnly
      guard let transceiver = peer.addTransceiver(with: track, init: initValue) else {
        throw CallMediaError.negotiationFailed
      }
      Self.limit(transceiver.sender, bitrate: 600_000, fps: 15)
      share.transceiver = transceiver
      try await publish(peer, tracks: { [["mid": transceiver.mid, "source": "screen"]] })
      share.mid = transceiver.mid
    }

    func pull() async {
      guard !ended else { return }
      guard !pulling else {
        pullQueued = true
        return
      }
      pulling = true
      defer {
        pulling = false
        if pullQueued {
          pullQueued = false
          Task { await self.pull() }
        }
      }
      guard let peer, let sessionID else { return }
      var retryAfter: Int?
      defer { schedulePullRetry(retryAfter) }
      do {
        let response = try await api.decode(
          SubscribeResponse.self, "POST", path("media/subscribe"), body: ["session_id": sessionID])
        guard peer === self.peer else { return }
        retryAfter = response.retryAfterSeconds
        for track in response.tracks { remoteTracks[track.mid] = track }
        guard response.requiresAnswer, let offer = response.offerSDP, !offer.isEmpty else { return }
        try await peer.applyRemote(RTCSessionDescription(type: .offer, sdp: offer))
        let answer = OpusSDP.tune(try await peer.makeAnswer(), maxAverageBitrate: payload.maxAudioBitrate)
        try await peer.applyLocal(RTCSessionDescription(type: .answer, sdp: answer))
        _ = try await api.send(
          "PUT", path("media/renegotiate"), body: ["session_id": sessionID, "answer_sdp": answer])
      } catch CallMediaError.trackNotReady(let seconds) {
        retryAfter = seconds
      } catch {
        return
      }
    }

    private func schedulePullRetry(_ retryAfterSeconds: Int?) {
      guard !ended, let delay = CallPullRetry.delay(retryAfterSeconds: retryAfterSeconds, attempt: pullRetries)
      else {
        if retryAfterSeconds == nil { pullRetries = 0 }
        return
      }
      pullRetries += 1
      pullRetry?.cancel()
      pullRetry = Task { @MainActor [weak self] in
        try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
        guard let self, !Task.isCancelled, !self.ended else { return }
        await self.pull()
      }
    }

    private func iceChanged(_ state: RTCIceConnectionState) {
      let now = Self.now()
      switch state {
      case .connected, .completed:
        run(machine.connected())
        if !everConnected {
          everConnected = true
          SupportCalls.shared.mediaConnected(callID: callID)
        }
      case .disconnected: transition(.lost) { $0.disconnected(at: now) }
      case .failed: transition(.lost) { $0.iceFailed(at: now) }
      default: publishState()
      }
    }

    private func run(_ actions: [CallConnectionMachine.Action]) {
      for action in actions {
        switch action {
        case .rebuildNow: rebuild()
        case .rebuildAfter(let delay):
          let task = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            self.run(self.machine.graceElapsed())
          }
          pending.append(task)
        case .giveUp:
          closePeer()
        }
      }
      publishState()
    }

    private func publishState() {
      guard !ended || machine.state == .failed else { return }
      emit(.connection(machine.state))
    }

    private func rebuild() {
      guard !ended else { return }
      guard !rebuilding else {
        rebuildQueued = true
        return
      }
      rebuilding = true
      Task { @MainActor in
        do {
          try await self.restartIce()
          self.rebuilding = false
        } catch {
          self.rebuilding = false
          self.run(self.machine.rebuildFailed(at: Self.now()))
        }
        if self.rebuildQueued {
          self.rebuildQueued = false
          if self.machine.state == .reconnecting { self.rebuild() }
        }
      }
    }

    private func startMonitor() {
      monitor.pathUpdateHandler = { [weak self] path in
        let available = path.status == .satisfied
        let kind = Self.kind(path)
        let signature =
          "\(available)|\(kind)|\(path.availableInterfaces.map(\.name).joined(separator: ","))"
        Task { @MainActor in self?.pathChanged(signature: signature, kind: kind, available: available) }
      }
      monitor.start(queue: DispatchQueue(label: "stackshift.support.calls.path"))
    }

    nonisolated static func kind(_ path: NWPath) -> String {
      guard path.status == .satisfied else { return "none" }
      if path.usesInterfaceType(.wifi) { return "wifi" }
      if path.usesInterfaceType(.cellular) { return "cellular" }
      if path.usesInterfaceType(.wiredEthernet) { return "ethernet" }
      return "other"
    }

    private func pathChanged(signature: String, kind: String, available: Bool) {
      network = kind
      defer { pathSignature = signature }
      guard let previous = pathSignature, previous != signature, !ended else { return }
      let now = Self.now()
      transition(.networkChanged) { $0.networkChanged(at: now, available: available) }
    }

    private func transition(
      _ reason: CallReconnectReason, _ step: (inout CallConnectionMachine) -> [CallConnectionMachine.Action]
    ) {
      let before = machine.state
      let actions = step(&machine)
      if before != .reconnecting, machine.state == .reconnecting, let since = machine.since {
        emit(
          .reconnecting(
            deadline: CallConnectionMachine.deadline(
              window: machine.window, since: since, now: Self.now(), wall: Date()),
            reason: reason, network: CallConnectionMachine.reportedNetwork(network)))
      }
      if reason == .networkChanged, actions.contains(.rebuildNow) { networkChangedPending = true }
      run(actions)
    }

    private func startLoop() {
      loop = Task { @MainActor [weak self] in
        while !Task.isCancelled {
          try? await Task.sleep(nanoseconds: 500_000_000)
          guard let self, !self.ended else { return }
          self.run(self.machine.tick(at: Self.now()))
          await self.sample()
          if Date().timeIntervalSince(self.lastUpload) >= self.payload.statsIntervalSeconds {
            await self.uploadStats(final: false)
          }
        }
      }
    }

    private func sample() async {
      guard let peer else { return }
      let reports = await peer.reports()
      let digest = CallStatsDigest.from(reports)
      lastDigest = digest
      let input = muted ? 0 : (digest.inputLevel ?? 0)
      if abs(input - lastInput) >= 0.02 {
        lastInput = input
        emit(.inputLevel(input))
      }
      var levels: [String: Double] = [participantID: input]
      for (mid, level) in digest.levelsByMID {
        guard let participant = remoteTracks[mid]?.participantID else { continue }
        levels[participant] = max(levels[participant] ?? 0, level)
      }
      let rounded = levels.mapValues { ($0 * 50).rounded() / 50 }
      if rounded != lastLevels {
        lastLevels = rounded
        emit(.levels(rounded))
      }
    }

    private func uploadStats(final: Bool) async {
      lastUpload = Date()
      if let peer { lastDigest = CallStatsDigest.from(await peer.reports()) }
      guard sessionID != nil else { return }
      let body = CallStatsUpload.body(
        sessionID: sessionID, digest: lastDigest, network: network, audioOnly: screen == nil,
        final: final, networkChanged: networkChangedPending)
      if (try? await api.send("POST", path("stats"), body: body)) != nil, body["network_changed"] != nil {
        networkChangedPending = false
      }
    }

    private func screenStoppedBySystem() async {
      guard screen != nil else { return }
      await stopScreenShare()
      emit(.shareEnded)
    }

    static func limit(_ sender: RTCRtpSender, bitrate: Int, fps: Int?) {
      let parameters = sender.parameters
      for encoding in parameters.encodings {
        encoding.maxBitrateBps = NSNumber(value: bitrate)
        if let fps { encoding.maxFramerate = NSNumber(value: fps) }
      }
      sender.parameters = parameters
    }

    static func microphonePermission() async -> CallMicPermission {
      let audio = AVAudioSession.sharedInstance()
      guard audio.isInputAvailable else { return .unavailable }
      switch audio.recordPermission {
      case .granted: return .granted
      case .denied: return .denied
      default:
        let granted = await withCheckedContinuation { continuation in
          audio.requestRecordPermission { continuation.resume(returning: $0) }
        }
        return granted ? .granted : .denied
      }
    }
  }

  final class PeerProxy: NSObject, RTCPeerConnectionDelegate {
    var onIce: ((RTCIceConnectionState) -> Void)?
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
    func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {
      onIce?(newState)
    }
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {}
  }

  extension RTCPeerConnection {
    static let noConstraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)

    func makeOffer() async throws -> String {
      try await withCheckedThrowingContinuation { continuation in
        offer(for: Self.noConstraints) { description, error in
          if let description { continuation.resume(returning: description.sdp) } else {
            continuation.resume(throwing: error ?? CallMediaError.negotiationFailed)
          }
        }
      }
    }

    func makeAnswer() async throws -> String {
      try await withCheckedThrowingContinuation { continuation in
        answer(for: Self.noConstraints) { description, error in
          if let description { continuation.resume(returning: description.sdp) } else {
            continuation.resume(throwing: error ?? CallMediaError.negotiationFailed)
          }
        }
      }
    }

    func applyLocal(_ description: RTCSessionDescription) async throws {
      try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
        setLocalDescription(description) { error in
          if let error { continuation.resume(throwing: error) } else { continuation.resume() }
        }
      }
    }

    func applyRemote(_ description: RTCSessionDescription) async throws {
      try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
        setRemoteDescription(description) { error in
          if let error { continuation.resume(throwing: error) } else { continuation.resume() }
        }
      }
    }

    func reports() async -> [(type: String, values: [String: Any])] {
      await withCheckedContinuation { continuation in
        statistics { report in
          continuation.resume(
            returning: report.statistics.values.map { stat in
              (type: stat.type, values: stat.values as [String: Any])
            })
        }
      }
    }
  }
#endif
