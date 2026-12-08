import Foundation

public enum CallConnectionState: String, Sendable, Equatable {
  case connecting, connected, reconnecting, failed
}

public enum CallMicPermission: String, Sendable, Equatable {
  case granted, denied, unavailable
}

public enum CallMediaEvent: Sendable, Equatable {
  case connection(CallConnectionState)
  case micPermission(CallMicPermission)
  case levels([String: Double])
  case inputLevel(Double)
  case shareEnded
  case audioRoute(current: CallAudioRoute, available: [CallAudioRoute])
  case reconnecting(deadline: Date, reason: CallReconnectReason, network: String)
}

public enum CallReconnectReason: String, Sendable, Equatable {
  case networkChanged = "network_changed"
  case lost
}

public struct CallInputDevice: Sendable, Equatable, Hashable {
  public let id: String
  public let label: String
  public init(id: String, label: String) {
    self.id = id
    self.label = label
  }
}

public struct CallMediaAPI: Sendable {
  public var baseURL: URL
  public var headers: @Sendable () async -> [String: String]
  public init(baseURL: URL, headers: @escaping @Sendable () async -> [String: String]) {
    self.baseURL = baseURL
    self.headers = headers
  }
  public init(baseURL: URL, headers: [String: String] = [:]) {
    self.init(baseURL: baseURL, headers: { headers })
  }
}

public struct CallMediaOptions: Sendable {
  public var inputDeviceID: String?
  public var callID: String?
  public var api: CallMediaAPI?
  public var listenOnly: Bool
  public init(
    inputDeviceID: String? = nil, callID: String? = nil, api: CallMediaAPI? = nil, listenOnly: Bool = false
  ) {
    self.inputDeviceID = inputDeviceID
    self.callID = callID
    self.api = api
    self.listenOnly = listenOnly
  }
}

public enum CallMediaError: Error, Equatable, Sendable {
  case notConfigured
  case unsupportedProvider(String)
  case invalidJoin
  case micDenied
  case micUnavailable
  case unknownInputDevice
  case screenShareUnavailable
  case screenShareActive
  case left
  case negotiationFailed
  case trackNotReady(retryAfterSeconds: Int)
  case http(Int, String)

  public var code: String {
    switch self {
    case .notConfigured: return "not_configured"
    case .unsupportedProvider: return "unsupported_provider"
    case .invalidJoin: return "invalid_join"
    case .micDenied: return "mic_denied"
    case .micUnavailable: return "mic_unavailable"
    case .unknownInputDevice: return "unknown_input_device"
    case .screenShareUnavailable: return "screen_share_unavailable"
    case .screenShareActive: return "screen_share_active"
    case .left: return "left"
    case .negotiationFailed: return "negotiation_failed"
    case .trackNotReady: return "media_track_not_ready"
    case .http(_, let code): return code
    }
  }
}

public struct CallMediaJoin: Sendable, Equatable {
  public let provider: String
  public let expiresAt: String?
  public let payload: Data

  public init(provider: String, expiresAt: String?, payload: Data) {
    self.provider = provider
    self.expiresAt = expiresAt
    self.payload = payload
  }

  public init(json: Data) throws {
    guard let object = try? JSONSerialization.jsonObject(with: json) as? [String: Any] else {
      throw CallMediaError.invalidJoin
    }
    try self.init(dictionary: object)
  }

  public init(dictionary: [String: Any]) throws {
    guard let provider = dictionary["provider"] as? String,
      let payload = dictionary["payload"] as? [String: Any],
      let data = try? JSONSerialization.data(withJSONObject: payload)
    else { throw CallMediaError.invalidJoin }
    self.init(provider: provider, expiresAt: dictionary["expires_at"] as? String, payload: data)
  }
}

public struct SupportCallJoin: Sendable {
  public let call: Data
  public let media: CallMediaJoin
}

struct ICEServerSpec: Decodable, Equatable {
  let urls: [String]
  let username: String?
  let credential: String?

  enum CodingKeys: String, CodingKey { case urls, username, credential }

  init(urls: [String], username: String?, credential: String?) {
    self.urls = urls
    self.username = username
    self.credential = credential
  }

  init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    if let list = try? values.decode([String].self, forKey: .urls) {
      urls = list
    } else {
      urls = [try values.decode(String.self, forKey: .urls)]
    }
    username = try values.decodeIfPresent(String.self, forKey: .username)
    credential = try values.decodeIfPresent(String.self, forKey: .credential)
  }
}

struct MediaPayload: Decodable, Equatable {
  var callID: String
  let participantID: String
  let statsIntervalSeconds: Double
  let reconnectSeconds: Double
  let maxAudioBitrate: Int

  enum CodingKeys: String, CodingKey {
    case callID = "call_id"
    case participantID = "participant_id"
    case statsIntervalSeconds = "stats_interval_seconds"
    case reconnectSeconds = "reconnect_seconds"
    case audio
  }

  struct Audio: Decodable {
    let maxBitrate: Int?
    enum CodingKeys: String, CodingKey { case maxBitrate = "max_bitrate" }
  }

  init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    callID = try values.decodeIfPresent(String.self, forKey: .callID) ?? ""
    participantID = try values.decode(String.self, forKey: .participantID)
    statsIntervalSeconds = max(5, try values.decodeIfPresent(Double.self, forKey: .statsIntervalSeconds) ?? 30)
    reconnectSeconds = max(5, try values.decodeIfPresent(Double.self, forKey: .reconnectSeconds) ?? 20)
    maxAudioBitrate = try values.decodeIfPresent(Audio.self, forKey: .audio)?.maxBitrate ?? 32000
  }

  static func parse(_ join: CallMediaJoin, callID: String? = nil) throws -> MediaPayload {
    guard join.provider == "cloudflare" else { throw CallMediaError.unsupportedProvider(join.provider) }
    guard var payload = try? JSONDecoder().decode(MediaPayload.self, from: join.payload) else {
      throw CallMediaError.invalidJoin
    }
    if let callID, !callID.isEmpty { payload.callID = callID }
    guard UUID(uuidString: payload.callID) != nil else { throw CallMediaError.invalidJoin }
    payload.callID = payload.callID.lowercased()
    return payload
  }
}

struct MediaSessionResponse: Decodable {
  let sessionID: String
  let iceServers: [ICEServerSpec]
  let expiresAt: String?
  enum CodingKeys: String, CodingKey {
    case sessionID = "session_id"
    case iceServers = "ice_servers"
    case expiresAt = "expires_at"
  }
  init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    sessionID = try values.decode(String.self, forKey: .sessionID)
    iceServers = try values.decodeIfPresent([ICEServerSpec].self, forKey: .iceServers) ?? []
    expiresAt = try values.decodeIfPresent(String.self, forKey: .expiresAt)
  }
}

struct PublishResponse: Decodable {
  let answerSDP: String
  let published: [RemoteTrackInfo]
  enum CodingKeys: String, CodingKey {
    case answerSDP = "answer_sdp"
    case published
  }
  init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    answerSDP = try values.decode(String.self, forKey: .answerSDP)
    published = try values.decodeIfPresent([RemoteTrackInfo].self, forKey: .published) ?? []
  }
}

struct RemoteTrackInfo: Decodable, Equatable {
  let mid: String
  let trackName: String?
  let source: String
  let sessionID: String?
  let participantID: String?
  enum CodingKeys: String, CodingKey {
    case mid, source
    case trackName = "track_name"
    case sessionID = "session_id"
    case participantID = "participant_id"
  }
  init(mid: String, trackName: String?, source: String, sessionID: String?, participantID: String?) {
    self.mid = mid
    self.trackName = trackName
    self.source = source
    self.sessionID = sessionID
    self.participantID = participantID
  }
  init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    mid = try values.decodeIfPresent(String.self, forKey: .mid) ?? ""
    trackName = try values.decodeIfPresent(String.self, forKey: .trackName)
    source = try values.decodeIfPresent(String.self, forKey: .source) ?? ""
    sessionID = try values.decodeIfPresent(String.self, forKey: .sessionID)
    participantID = try values.decodeIfPresent(String.self, forKey: .participantID)
  }
}

struct SubscribeResponse: Decodable {
  let requiresAnswer: Bool
  let offerSDP: String?
  let tracks: [RemoteTrackInfo]
  let retryAfterSeconds: Int?
  enum CodingKeys: String, CodingKey {
    case requiresAnswer = "requires_answer"
    case offerSDP = "offer_sdp"
    case tracks
    case retryAfterSeconds = "retry_after_seconds"
  }
  init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    requiresAnswer = try values.decodeIfPresent(Bool.self, forKey: .requiresAnswer) ?? false
    offerSDP = try values.decodeIfPresent(String.self, forKey: .offerSDP)
    tracks = (try values.decodeIfPresent([RemoteTrackInfo].self, forKey: .tracks) ?? []).filter { !$0.mid.isEmpty }
    retryAfterSeconds = try values.decodeIfPresent(Int.self, forKey: .retryAfterSeconds)
  }
}

enum CallPullRetry {
  static let maxAttempts = 10

  static func delay(retryAfterSeconds: Int?, attempt: Int) -> TimeInterval? {
    guard let retryAfterSeconds, attempt < maxAttempts else { return nil }
    return TimeInterval(max(1, retryAfterSeconds))
  }
}
