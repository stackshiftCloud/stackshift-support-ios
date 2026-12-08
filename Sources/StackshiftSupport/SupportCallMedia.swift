import Foundation

public struct SupportMediaJoin: Sendable {
    public let provider: String
    public let expiresAt: String
    public let payload: Data
    public init(provider: String, expiresAt: String, payload: Data) {
        self.provider = provider
        self.expiresAt = expiresAt
        self.payload = payload
    }
}

public struct SupportCallMediaAPI: Sendable {
    public let baseURL: URL
    public let headers: @Sendable () async -> [String: String]
    public init(baseURL: URL, headers: @escaping @Sendable () async -> [String: String]) {
        self.baseURL = baseURL
        self.headers = headers
    }
    public init(baseURL: URL, headers: [String: String] = [:]) {
        self.init(baseURL: baseURL, headers: { headers })
    }
}

public struct SupportCallMediaOptions: Sendable {
    public let callId: String
    public let api: SupportCallMediaAPI
    public let inputDeviceId: String?
    public let listenOnly: Bool
    public init(callId: String, api: SupportCallMediaAPI, inputDeviceId: String? = nil, listenOnly: Bool = false) {
        self.callId = callId
        self.api = api
        self.inputDeviceId = inputDeviceId
        self.listenOnly = listenOnly
    }
}

public struct SupportAudioDevice: Sendable, Hashable {
    public let id: String
    public let label: String
    public init(id: String, label: String) {
        self.id = id
        self.label = label
    }
}

public enum SupportCallConnection: Sendable { case connecting, connected, reconnecting, failed }

public enum SupportMicPermission: Sendable { case granted, denied, unavailable }

public enum SupportAudioRoute: String, Sendable, CaseIterable { case receiver, speaker, bluetooth, wired }

public enum SupportReconnectReason: String, Sendable {
    case networkChanged = "network_changed"
    case lost
}

public enum SupportNetworkKind: String, Sendable { case wifi, cellular, ethernet, unknown }

public enum SupportCallMediaEvent: Sendable {
    case connection(SupportCallConnection)
    case micPermission(SupportMicPermission)
    case levels([String: Float])
    case inputLevel(Float)
    case shareEnded
    case audioRoute(current: SupportAudioRoute, available: [SupportAudioRoute])
    case reconnecting(deadlineAt: Date, reason: SupportReconnectReason, network: SupportNetworkKind)
}

public protocol SupportCallMediaSession: AnyObject, Sendable {
    var events: AsyncStream<SupportCallMediaEvent> { get }
    func setMuted(_ muted: Bool)
    func setInputDevice(_ id: String)
    func inputDevices() -> [SupportAudioDevice]
    func startScreenShare() async throws
    func stopScreenShare()
    func audioRoutes() async -> [SupportAudioRoute]
    func setAudioRoute(_ route: SupportAudioRoute) async throws
    func syncTracks() async
    func leave() async
}

public protocol SupportCallMediaEngine: Sendable {
    func start(join: SupportMediaJoin, options: SupportCallMediaOptions) async throws -> any SupportCallMediaSession
}

@MainActor
public final class SupportCallRequests: ObservableObject {
    @Published public private(set) var requested: String?
    nonisolated init() {}
    public func open(_ callID: String) { requested = callID }
    public func consume(_ callID: String) { if requested == callID { requested = nil } }
}

final class SupportCallBridge: @unchecked Sendable {
    private let lock = NSLock()
    private var engine: (any SupportCallMediaEngine)?
    let requests = SupportCallRequests()
    var media: (any SupportCallMediaEngine)? {
        get { lock.lock(); defer { lock.unlock() }; return engine }
        set { lock.lock(); engine = newValue; lock.unlock() }
    }
}

extension StackshiftSupportClient {
    public nonisolated var callMedia: (any SupportCallMediaEngine)? {
        get { callBridge.media }
        set { callBridge.media = newValue }
    }
    public nonisolated var callRequests: SupportCallRequests { callBridge.requests }
    public nonisolated func openCall(callID: String) {
        let requests = callBridge.requests
        Task { @MainActor in requests.open(callID) }
    }
}
