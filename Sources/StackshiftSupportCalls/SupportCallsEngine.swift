#if os(iOS) && canImport(StackshiftSupport)
  import AVFoundation
  import Foundation
  import StackshiftSupport

  public enum StackshiftSupportCalls {
    public static func engine() -> any SupportCallMediaEngine { SupportCallsMediaEngine() }
  }

  extension SupportCalls {
    public func configure(
      client: StackshiftSupportClient, apiOrigin: URL, options: SupportCallsOptions = SupportCallsOptions()
    ) {
      configure(auth: SupportCallsClientAuth(client: client, apiOrigin: apiOrigin), options: options)
      client.callMedia = StackshiftSupportCalls.engine()
      onOpenCall = { client.openCall(callID: $0) }
    }
  }

  struct SupportCallsMediaEngine: SupportCallMediaEngine {
    func start(join: SupportMediaJoin, options: SupportCallMediaOptions) async throws
      -> any SupportCallMediaSession
    {
      try await Self.open(join: join, options: options)
    }

    @MainActor
    static func open(join: SupportMediaJoin, options: SupportCallMediaOptions) async throws
      -> any SupportCallMediaSession
    {
      let media = CallMediaJoin(provider: join.provider, expiresAt: join.expiresAt, payload: join.payload)
      let local = CallMediaOptions(
        inputDeviceID: options.inputDeviceId, callID: options.callId,
        api: CallMediaAPI(baseURL: options.api.baseURL, headers: options.api.headers),
        listenOnly: options.listenOnly)
      do {
        let session = try await CallMedia.start(join: media, options: local)
        return SupportCallsMediaSessionAdapter(session: session)
      } catch CallMediaError.micDenied {
        return SupportCallsMediaSessionAdapter(blocked: .denied)
      } catch CallMediaError.micUnavailable {
        return SupportCallsMediaSessionAdapter(blocked: .unavailable)
      }
    }
  }

  final class SupportCallsMediaSessionAdapter: SupportCallMediaSession, @unchecked Sendable {
    let events: AsyncStream<SupportCallMediaEvent>
    private let continuation: AsyncStream<SupportCallMediaEvent>.Continuation
    private let session: CallMediaSession?

    @MainActor
    init(session: CallMediaSession) {
      self.session = session
      (events, continuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(64))
      let continuation = continuation
      if !session.listenOnly { continuation.yield(.micPermission(.granted)) }
      continuation.yield(.connection(Self.map(session.connectionState)))
      if let route = Self.map(session.audioRouteEvent()) { continuation.yield(route) }
      session.onEvent = { event in
        if let mapped = Self.map(event) { continuation.yield(mapped) }
      }
    }

    init(blocked: SupportMicPermission) {
      session = nil
      (events, continuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(64))
      continuation.yield(.micPermission(blocked))
    }

    deinit { continuation.finish() }

    func setMuted(_ muted: Bool) {
      guard let session else { return }
      Task { @MainActor in session.setMuted(muted) }
    }

    func setInputDevice(_ id: String) {
      guard let session else { return }
      Task { @MainActor in try? session.setInputDevice(id) }
    }

    func inputDevices() -> [SupportAudioDevice] {
      (AVAudioSession.sharedInstance().availableInputs ?? []).map {
        SupportAudioDevice(id: $0.uid, label: $0.portName)
      }
    }

    func audioRoutes() async -> [SupportAudioRoute] {
      guard let session else { return [] }
      return await session.audioRoutes().map(Self.map)
    }

    func setAudioRoute(_ route: SupportAudioRoute) async throws {
      guard let session else { throw CallMediaError.left }
      guard let local = CallAudioRoute(rawValue: route.rawValue) else { throw CallMediaError.unknownInputDevice }
      try await session.setAudioRoute(local)
    }

    func startScreenShare() async throws {
      guard let session else { throw CallMediaError.left }
      try await session.startScreenShare()
    }

    func stopScreenShare() {
      guard let session else { return }
      Task { @MainActor in await session.stopScreenShare() }
    }

    func syncTracks() async {
      await session?.syncTracks()
    }

    func leave() async {
      await session?.leave()
      continuation.finish()
    }

    static func map(_ state: CallConnectionState) -> SupportCallConnection {
      switch state {
      case .connecting: return .connecting
      case .connected: return .connected
      case .reconnecting: return .reconnecting
      case .failed: return .failed
      }
    }

    static func map(_ event: CallMediaEvent) -> SupportCallMediaEvent? {
      switch event {
      case .connection(let state): return .connection(map(state))
      case .micPermission(let permission):
        switch permission {
        case .granted: return .micPermission(.granted)
        case .denied: return .micPermission(.denied)
        case .unavailable: return .micPermission(.unavailable)
        }
      case .levels(let levels): return .levels(levels.mapValues { Float($0) })
      case .inputLevel(let level): return .inputLevel(Float(level))
      case .shareEnded: return .shareEnded
      case .audioRoute(let current, let available):
        return .audioRoute(current: map(current), available: available.map(map))
      case .reconnecting(let deadline, let reason, let network):
        return .reconnecting(
          deadlineAt: deadline,
          reason: reason == .networkChanged ? .networkChanged : .lost,
          network: SupportNetworkKind(rawValue: network) ?? .unknown)
      }
    }

    static func map(_ route: CallAudioRoute) -> SupportAudioRoute {
      SupportAudioRoute(rawValue: route.rawValue) ?? .receiver
    }
  }
#endif
