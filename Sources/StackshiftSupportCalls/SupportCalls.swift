#if os(iOS)
  import AVFoundation
  @preconcurrency import CallKit
  import PushKit
  import UIKit
  import WebRTC

  public struct SupportCallsOptions: Sendable {
    public var appID: String
    public var voipPushEnabled: Bool
    public var callKitAllowed: Bool?
    public var displayName: String?
    public var iconTemplateImageData: Data?
    public var ringtoneSound: String?
    public var ringSeconds: Double

    public init(
      appID: String = Bundle.main.bundleIdentifier ?? "", voipPushEnabled: Bool = false,
      callKitAllowed: Bool? = nil, displayName: String? = nil, iconTemplateImageData: Data? = nil,
      ringtoneSound: String? = nil, ringSeconds: Double = 45
    ) {
      self.appID = appID
      self.voipPushEnabled = voipPushEnabled
      self.callKitAllowed = callKitAllowed
      self.displayName = displayName
      self.iconTemplateImageData = iconTemplateImageData
      self.ringtoneSound = ringtoneSound
      self.ringSeconds = ringSeconds
    }
  }

  @MainActor
  public final class SupportCalls {
    public static let shared = SupportCalls()

    public var onOpenCall: ((String) -> Void)? {
      didSet {
        guard let onOpenCall else { return }
        let queued = pendingOpen
        pendingOpen.removeAll()
        queued.forEach(onOpenCall)
      }
    }
    public var onCallEndedBySystem: ((String) -> Void)?
    public private(set) var options = SupportCallsOptions()
    public private(set) var callKitAllowed = false
    public var capabilities: SupportCallCapabilities {
      .ios(callKitAllowed: callKitAllowed, voipToken: voipToken)
    }

    struct SystemCall {
      let callID: String
      let outgoing: Bool
      var answered = false
      var endingLocally = false
    }

    var api: CallsAPI?
    private var provider: CXProvider?
    private var providerProxy: ProviderProxy?
    private let controller = CXCallController()
    private var registry: PKPushRegistry?
    private var pushProxy: PushProxy?
    private var alertToken: String?
    private var voipToken: String?
    private var calls: [UUID: SystemCall] = [:]
    private var pendingOpen: [String] = []
    private var audioActive = false
    private weak var session: CallMediaSession?

    public func configure(
      auth: SupportCallsAuthorizing, options: SupportCallsOptions = SupportCallsOptions(),
      transport: URLSession = .shared
    ) {
      api = CallsAPI(auth: auth, transport: transport)
      self.options = options
      callKitAllowed =
        options.callKitAllowed
        ?? SupportCallCapabilities.callKitAllowed(regionCode: Locale.current.region?.identifier)
      if callKitAllowed, provider == nil {
        let config = CXProviderConfiguration()
        config.supportsVideo = false
        config.maximumCallGroups = 1
        config.maximumCallsPerCallGroup = 1
        config.supportedHandleTypes = [.generic]
        config.includesCallsInRecents = false
        config.iconTemplateImageData = options.iconTemplateImageData
        config.ringtoneSound = options.ringtoneSound
        let provider = CXProvider(configuration: config)
        let proxy = ProviderProxy(owner: self)
        provider.setDelegate(proxy, queue: nil)
        self.provider = provider
        providerProxy = proxy
      }
      if callKitAllowed, options.voipPushEnabled, registry == nil {
        let registry = PKPushRegistry(queue: .main)
        let proxy = PushProxy(owner: self)
        registry.delegate = proxy
        registry.desiredPushTypes = [.voIP]
        self.registry = registry
        pushProxy = proxy
      }
    }

    public func setAlertDeviceToken(_ token: Data) {
      setAlertDeviceToken(hex: SupportCallHex.string(token))
    }

    public func setAlertDeviceToken(hex: String) {
      alertToken = hex
      Task { try? await registerDevice() }
    }

    public func registerDevice() async throws {
      guard let api, let alertToken else { return }
      _ = try await api.send(
        "PUT", "/devices",
        body: SupportCallCapabilities.deviceBody(
          appID: options.appID, alertToken: alertToken, voipToken: voipToken,
          capabilities: capabilities))
    }

    @discardableResult
    public func handleNotification(_ userInfo: [AnyHashable: Any]) -> Bool {
      guard let push = SupportCallPush.parse(userInfo) else { return false }
      open(push.callID)
      return true
    }

    public func join(callID: String, deviceLabel: String? = nil) async throws -> SupportCallJoin {
      guard let api else { throw CallMediaError.notConfigured }
      var body: [String: Any] = [:]
      if let deviceLabel { body["device_label"] = deviceLabel }
      let data = try await api.send("POST", "/calls/\(CallsAPI.segment(callID))/join", body: body)
      guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
        let call = object["call"] as? [String: Any], let media = object["media"] as? [String: Any]
      else { throw CallMediaError.invalidJoin }
      return SupportCallJoin(
        call: try JSONSerialization.data(withJSONObject: call), media: try CallMediaJoin(dictionary: media))
    }

    public func decline(callID: String) async throws {
      guard let api else { throw CallMediaError.notConfigured }
      _ = try await api.send("POST", "/calls/\(CallsAPI.segment(callID))/decline", body: [:])
      reportEnded(callID: callID, reason: .declinedElsewhere)
    }

    public func reportEnded(callID: String) {
      reportEnded(callID: callID, reason: .remoteEnded)
    }

    func reportEnded(callID: String, reason: CXCallEndedReason) {
      guard let uuid = UUID(uuidString: callID), calls.removeValue(forKey: uuid) != nil else { return }
      provider?.reportCall(with: uuid, endedAt: nil, reason: reason)
    }

    private func open(_ callID: String) {
      if let onOpenCall { onOpenCall(callID) } else { pendingOpen.append(callID) }
    }

    private var callerLabel: String {
      options.displayName ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
        ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Support"
    }

    private func prepareCallKitAudio() {
      let audio = RTCAudioSession.sharedInstance()
      audio.useManualAudio = true
      audio.lockForConfiguration()
      try? audio.setConfiguration(RTCAudioSessionConfiguration.webRTC())
      audio.unlockForConfiguration()
    }

    private func automaticAudio(active: Bool) {
      let audio = RTCAudioSession.sharedInstance()
      audio.useManualAudio = false
      audio.lockForConfiguration()
      try? audio.setConfiguration(RTCAudioSessionConfiguration.webRTC(), active: active)
      audio.unlockForConfiguration()
    }

    func attach(_ session: CallMediaSession) {
      self.session = session
      guard provider != nil, let uuid = UUID(uuidString: session.callID) else {
        automaticAudio(active: true)
        return
      }
      prepareCallKitAudio()
      if calls[uuid] != nil {
        RTCAudioSession.sharedInstance().isAudioEnabled = audioActive
        return
      }
      calls[uuid] = SystemCall(callID: session.callID, outgoing: true)
      let action = CXStartCallAction(call: uuid, handle: CXHandle(type: .generic, value: callerLabel))
      action.isVideo = false
      controller.request(CXTransaction(action: action)) { [weak self] error in
        guard error != nil else { return }
        Task { @MainActor in
          self?.calls.removeValue(forKey: uuid)
          self?.automaticAudio(active: true)
        }
      }
    }

    func detach(_ session: CallMediaSession) {
      if self.session === session { self.session = nil }
      guard let uuid = UUID(uuidString: session.callID), var call = calls[uuid] else {
        automaticAudio(active: false)
        return
      }
      call.endingLocally = true
      calls[uuid] = call
      controller.request(CXTransaction(action: CXEndCallAction(call: uuid))) { [weak self] error in
        guard error != nil else { return }
        Task { @MainActor in
          self?.calls.removeValue(forKey: uuid)
          self?.provider?.reportCall(with: uuid, endedAt: nil, reason: .remoteEnded)
        }
      }
    }

    func mediaConnected(callID: String) {
      guard let uuid = UUID(uuidString: callID), calls[uuid]?.outgoing == true else { return }
      provider?.reportOutgoingCall(with: uuid, connectedAt: nil)
    }

    func systemMuteChanged(callID: String, muted: Bool) {
      guard let uuid = UUID(uuidString: callID), calls[uuid] != nil else { return }
      controller.request(CXTransaction(action: CXSetMutedCallAction(call: uuid, muted: muted))) { _ in }
    }

    func incomingPush(_ payload: [AnyHashable: Any], completion: @escaping () -> Void) {
      guard let provider else {
        if let push = SupportCallPush.parse(payload) { open(push.callID) }
        completion()
        return
      }
      guard let push = SupportCallPush.parse(payload), let uuid = UUID(uuidString: push.callID) else {
        let uuid = UUID()
        provider.reportNewIncomingCall(with: uuid, update: CXCallUpdate()) { _ in
          provider.reportCall(with: uuid, endedAt: nil, reason: .failed)
          completion()
        }
        return
      }
      let name = push.callerName ?? callerLabel
      let update = CXCallUpdate()
      update.remoteHandle = CXHandle(type: .generic, value: name)
      update.localizedCallerName = name
      update.hasVideo = false
      update.supportsHolding = false
      update.supportsGrouping = false
      update.supportsUngrouping = false
      update.supportsDTMF = false
      prepareCallKitAudio()
      provider.reportNewIncomingCall(with: uuid, update: update) { [weak self] error in
        Task { @MainActor in
          if error == nil, let self, self.calls[uuid] == nil {
            self.calls[uuid] = SystemCall(callID: push.callID, outgoing: false)
            self.expireRing(uuid)
          }
          completion()
        }
      }
    }

    private func expireRing(_ uuid: UUID) {
      let seconds = options.ringSeconds
      Task { @MainActor [weak self] in
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        guard let self, let call = self.calls[uuid], !call.outgoing, !call.answered else { return }
        self.reportEnded(callID: call.callID, reason: .unanswered)
      }
    }

    func voipTokenChanged(_ token: Data?) {
      voipToken = token.map(SupportCallHex.string)
      Task { try? await registerDevice() }
    }

    func performStart(_ action: CXStartCallAction) {
      prepareCallKitAudio()
      action.fulfill()
      provider?.reportOutgoingCall(with: action.callUUID, startedConnectingAt: nil)
    }

    func performAnswer(_ action: CXAnswerCallAction) {
      guard var call = calls[action.callUUID] else {
        action.fail()
        return
      }
      call.answered = true
      calls[action.callUUID] = call
      prepareCallKitAudio()
      action.fulfill()
      open(call.callID)
    }

    func performEnd(_ action: CXEndCallAction) {
      let call = calls.removeValue(forKey: action.callUUID)
      action.fulfill()
      guard let call, !call.endingLocally else { return }
      let api = api
      let path = "/calls/\(CallsAPI.segment(call.callID))"
      if !call.outgoing && !call.answered {
        Task { _ = try? await api?.send("POST", path + "/decline", body: [:]) }
        return
      }
      let active = session?.callID == call.callID ? session : nil
      Task {
        _ = try? await api?.send("POST", path + "/end", body: ["reason": "caller_hangup"])
        await active?.endedBySystem()
      }
      onCallEndedBySystem?(call.callID)
    }

    func performMute(_ action: CXSetMutedCallAction) {
      if let session, session.callID == calls[action.callUUID]?.callID {
        session.setMuted(action.isMuted, fromSystem: true)
      }
      action.fulfill()
    }

    func audioActivated(_ audio: AVAudioSession) {
      audioActive = true
      let rtc = RTCAudioSession.sharedInstance()
      rtc.audioSessionDidActivate(audio)
      rtc.isAudioEnabled = true
    }

    func audioDeactivated(_ audio: AVAudioSession) {
      audioActive = false
      let rtc = RTCAudioSession.sharedInstance()
      rtc.audioSessionDidDeactivate(audio)
      rtc.isAudioEnabled = false
    }

    func providerReset() {
      calls.removeAll()
      audioActive = false
      if let session { Task { await session.leave() } }
    }
  }

  final class ProviderProxy: NSObject, CXProviderDelegate {
    weak var owner: SupportCalls?
    init(owner: SupportCalls) { self.owner = owner }

    func providerDidReset(_ provider: CXProvider) {
      MainActor.assumeIsolated { owner?.providerReset() }
    }
    func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
      MainActor.assumeIsolated { owner?.performStart(action) ?? action.fail() }
    }
    func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
      MainActor.assumeIsolated { owner?.performAnswer(action) ?? action.fail() }
    }
    func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
      MainActor.assumeIsolated { owner?.performEnd(action) ?? action.fulfill() }
    }
    func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
      MainActor.assumeIsolated { owner?.performMute(action) ?? action.fail() }
    }
    func provider(_ provider: CXProvider, perform action: CXSetHeldCallAction) {
      action.fail()
    }
    func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
      MainActor.assumeIsolated { owner?.audioActivated(audioSession) }
    }
    func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) {
      MainActor.assumeIsolated { owner?.audioDeactivated(audioSession) }
    }
  }

  final class PushProxy: NSObject, PKPushRegistryDelegate {
    weak var owner: SupportCalls?
    init(owner: SupportCalls) { self.owner = owner }

    func pushRegistry(
      _ registry: PKPushRegistry, didUpdate pushCredentials: PKPushCredentials, for type: PKPushType
    ) {
      guard type == .voIP else { return }
      MainActor.assumeIsolated { owner?.voipTokenChanged(pushCredentials.token) }
    }

    func pushRegistry(_ registry: PKPushRegistry, didInvalidatePushTokenFor type: PKPushType) {
      guard type == .voIP else { return }
      MainActor.assumeIsolated { owner?.voipTokenChanged(nil) }
    }

    func pushRegistry(
      _ registry: PKPushRegistry, didReceiveIncomingPushWith payload: PKPushPayload, for type: PKPushType,
      completion: @escaping () -> Void
    ) {
      let values = payload.dictionaryPayload
      MainActor.assumeIsolated {
        if let owner { owner.incomingPush(values, completion: completion) } else { completion() }
      }
    }
  }
#endif
