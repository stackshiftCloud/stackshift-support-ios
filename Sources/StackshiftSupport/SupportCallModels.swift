import Foundation

public struct SupportCallsConfig: Decodable, Sendable, Equatable {
  public let enabled: Bool
  public init(enabled: Bool) { self.enabled = enabled }
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    enabled = (try? values.decodeIfPresent(Bool.self, forKey: .enabled)) ?? false
  }
  enum CodingKeys: String, CodingKey { case enabled }
}

public struct SupportCallRecordingPolicy: Decodable, Sendable, Equatable {
  public let enabled: Bool
  public let retentionDays: Int
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    enabled = try values.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
    retentionDays = try values.decodeIfPresent(Int.self, forKey: .retentionDays) ?? 0
  }
  enum CodingKeys: String, CodingKey {
    case enabled
    case retentionDays = "retention_days"
  }
}

public struct SupportCallbackOptions: Decodable, Sendable, Equatable {
  public let asap: Bool
  public let slots: Bool
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    asap = try values.decodeIfPresent(Bool.self, forKey: .asap) ?? false
    slots = try values.decodeIfPresent(Bool.self, forKey: .slots) ?? false
  }
  enum CodingKeys: String, CodingKey { case asap, slots }
}

public struct SupportCallAvailability: Decodable, Sendable, Equatable {
  public let enabled: Bool
  public let state: String
  public let answeredBy: String
  public let hoursLabel: String?
  public let openUntilLabel: String?
  public let retryAfterSeconds: Int?
  public let recording: SupportCallRecordingPolicy?
  public let screenShareAllowed: Bool
  public let callback: SupportCallbackOptions?
  public let ringSeconds: Int
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    enabled = try values.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
    state = try values.decodeIfPresent(String.self, forKey: .state) ?? "paused"
    answeredBy = try values.decodeIfPresent(String.self, forKey: .answeredBy) ?? "team"
    hoursLabel = try values.decodeIfPresent(String.self, forKey: .hoursLabel)
    openUntilLabel = try values.decodeIfPresent(String.self, forKey: .openUntilLabel)
    retryAfterSeconds = try values.decodeIfPresent(Int.self, forKey: .retryAfterSeconds)
    recording = try? values.decodeIfPresent(SupportCallRecordingPolicy.self, forKey: .recording)
    screenShareAllowed = try values.decodeIfPresent(Bool.self, forKey: .screenShareAllowed) ?? false
    callback = try? values.decodeIfPresent(SupportCallbackOptions.self, forKey: .callback)
    ringSeconds = try values.decodeIfPresent(Int.self, forKey: .ringSeconds) ?? 45
  }
  enum CodingKeys: String, CodingKey {
    case enabled, state, recording, callback
    case answeredBy = "answered_by"
    case hoursLabel = "hours_label"
    case openUntilLabel = "open_until_label"
    case retryAfterSeconds = "retry_after_seconds"
    case screenShareAllowed = "screen_share_allowed"
    case ringSeconds = "ring_seconds"
  }
}

public struct SupportCallParticipant: Decodable, Sendable, Equatable, Identifiable {
  public let id: String
  public let kind: String
  public let displayName: String
  public let avatarURL: String?
  public let leftAt: String?
  enum CodingKeys: String, CodingKey {
    case id, kind
    case displayName = "display_name"
    case avatarURL = "avatar_url"
    case leftAt = "left_at"
  }
}

public struct SupportCallCounter: Decodable, Sendable, Equatable {
  public let attempt: Int
  public let maxAttempts: Int
  enum CodingKeys: String, CodingKey {
    case attempt
    case maxAttempts = "max_attempts"
  }
}

public struct SupportCallReconnect: Decodable, Sendable, Equatable {
  public let attempt: Int
  public let maxAttempts: Int
  public let deadlineAt: String?
  public let reason: String?
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    attempt = try values.decode(Int.self, forKey: .attempt)
    maxAttempts = try values.decode(Int.self, forKey: .maxAttempts)
    deadlineAt = try? values.decodeIfPresent(String.self, forKey: .deadlineAt)
    reason = try? values.decodeIfPresent(String.self, forKey: .reason)
  }
  enum CodingKeys: String, CodingKey {
    case attempt, reason
    case maxAttempts = "max_attempts"
    case deadlineAt = "deadline_at"
  }
}

public struct SupportCallSummary: Decodable, Sendable, Equatable {
  public let status: String
  public let bullets: [String]
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    status = try values.decodeIfPresent(String.self, forKey: .status) ?? "none"
    bullets = try values.decodeIfPresent([String].self, forKey: .bullets) ?? []
  }
  enum CodingKeys: String, CodingKey { case status, bullets }
}

public struct SupportCall: Decodable, Sendable, Equatable, Identifiable {
  public let id: String
  public let conversationID: String
  public let state: String
  public let answeredBy: String
  public let participants: [SupportCallParticipant]
  public let startedAt: String?
  public let connectedAt: String?
  public let endedAt: String?
  public let endedReason: String?
  public let durationSeconds: Int
  public let recordingActive: Bool
  public let recordingRetentionDays: Int
  public let screenShareAllowed: Bool
  public let screenShareActive: Bool
  public let ring: SupportCallCounter?
  public let reconnect: SupportCallReconnect?
  public let callbackOffered: Bool
  public let summary: SupportCallSummary?
  public let transcriptAvailable: Bool
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    id = try values.decode(String.self, forKey: .id)
    conversationID = try values.decode(String.self, forKey: .conversationID)
    state = try values.decode(String.self, forKey: .state)
    answeredBy = try values.decodeIfPresent(String.self, forKey: .answeredBy) ?? "team"
    participants = try values.decodeIfPresent([SupportCallParticipant].self, forKey: .participants) ?? []
    startedAt = try values.decodeIfPresent(String.self, forKey: .startedAt)
    connectedAt = try values.decodeIfPresent(String.self, forKey: .connectedAt)
    endedAt = try values.decodeIfPresent(String.self, forKey: .endedAt)
    endedReason = try values.decodeIfPresent(String.self, forKey: .endedReason)
    durationSeconds = try values.decodeIfPresent(Int.self, forKey: .durationSeconds) ?? 0
    let recording = try? values.nestedContainer(keyedBy: FlagKeys.self, forKey: .recording)
    recordingActive = (try? recording?.decodeIfPresent(Bool.self, forKey: .active)) ?? false
    recordingRetentionDays = (try? recording?.decodeIfPresent(Int.self, forKey: .retentionDays)) ?? 0
    let share = try? values.nestedContainer(keyedBy: FlagKeys.self, forKey: .screenShare)
    screenShareAllowed = (try? share?.decodeIfPresent(Bool.self, forKey: .allowed)) ?? false
    screenShareActive = (try? share?.decodeIfPresent(Bool.self, forKey: .active)) ?? false
    ring = try? values.decodeIfPresent(SupportCallCounter.self, forKey: .ring)
    reconnect = try? values.decodeIfPresent(SupportCallReconnect.self, forKey: .reconnect)
    callbackOffered = try values.decodeIfPresent(Bool.self, forKey: .callbackOffered) ?? false
    summary = try? values.decodeIfPresent(SupportCallSummary.self, forKey: .summary)
    transcriptAvailable = try values.decodeIfPresent(Bool.self, forKey: .transcriptAvailable) ?? false
  }
  enum CodingKeys: String, CodingKey {
    case id, state, participants, recording, ring, reconnect, summary
    case conversationID = "conversation_id"
    case answeredBy = "answered_by"
    case startedAt = "started_at"
    case connectedAt = "connected_at"
    case endedAt = "ended_at"
    case endedReason = "ended_reason"
    case durationSeconds = "duration_seconds"
    case screenShare = "screen_share"
    case callbackOffered = "callback_offered"
    case transcriptAvailable = "transcript_available"
  }
  enum FlagKeys: String, CodingKey {
    case active, allowed
    case retentionDays = "retention_days"
  }
  public var live: Bool { state != "ended" }
  public var staff: SupportCallParticipant? {
    participants.last { $0.kind == "staff" && $0.leftAt == nil }
  }
  public var ai: SupportCallParticipant? {
    participants.last { $0.kind == "ai" && $0.leftAt == nil }
  }
}

public struct SupportCallSpeaker: Decodable, Sendable, Equatable {
  public let kind: String
  public let participantID: String?
  public let displayName: String
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    kind = try values.decodeIfPresent(String.self, forKey: .kind) ?? "system"
    participantID = try values.decodeIfPresent(String.self, forKey: .participantID)
    displayName = try values.decodeIfPresent(String.self, forKey: .displayName) ?? ""
  }
  enum CodingKeys: String, CodingKey {
    case kind
    case participantID = "participant_id"
    case displayName = "display_name"
  }
}

public struct SupportCallActivity: Decodable, Sendable, Equatable {
  public let label: String
}

public struct SupportCallSegment: Decodable, Sendable, Equatable, Identifiable {
  public let id: String
  public let callID: String
  public let speaker: SupportCallSpeaker
  public let text: String
  public let final: Bool
  public let startedMs: Int
  public let activity: SupportCallActivity?
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    id = try values.decode(String.self, forKey: .id)
    callID = try values.decode(String.self, forKey: .callID)
    speaker = try values.decode(SupportCallSpeaker.self, forKey: .speaker)
    text = try values.decodeIfPresent(String.self, forKey: .text) ?? ""
    final = try values.decodeIfPresent(Bool.self, forKey: .final) ?? false
    startedMs = try values.decodeIfPresent(Int.self, forKey: .startedMs) ?? 0
    activity = try? values.decodeIfPresent(SupportCallActivity.self, forKey: .activity)
  }
  enum CodingKeys: String, CodingKey {
    case id, speaker, text, final, activity
    case callID = "call_id"
    case startedMs = "started_ms"
  }
}

public struct SupportCallTranscript: Decodable, Sendable {
  public let segments: [SupportCallSegment]
}

public struct SupportCallback: Decodable, Sendable, Equatable, Identifiable {
  public let id: String
  public let conversationID: String
  public let kind: String
  public let scheduledFor: String?
  public let queuePosition: Int?
  public let state: String
  public let reminderEmail: Bool
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    id = try values.decode(String.self, forKey: .id)
    conversationID = try values.decode(String.self, forKey: .conversationID)
    kind = try values.decodeIfPresent(String.self, forKey: .kind) ?? "asap"
    scheduledFor = try values.decodeIfPresent(String.self, forKey: .scheduledFor)
    queuePosition = try values.decodeIfPresent(Int.self, forKey: .queuePosition)
    state = try values.decodeIfPresent(String.self, forKey: .state) ?? "waiting"
    reminderEmail = (try? values.decodeIfPresent(Bool.self, forKey: .reminderEmail)) ?? false
  }
  enum CodingKeys: String, CodingKey {
    case id, kind, state
    case conversationID = "conversation_id"
    case scheduledFor = "scheduled_for"
    case queuePosition = "queue_position"
    case reminderEmail = "reminder_email"
  }
  public var waiting: Bool { state == "waiting" || state == "ringing" }
}

public struct SupportCallbackSlot: Decodable, Sendable, Equatable, Identifiable {
  public let startsAt: String
  public let label: String
  public var id: String { startsAt }
  enum CodingKeys: String, CodingKey {
    case label
    case startsAt = "starts_at"
  }
}

public struct SupportCallbackSlots: Decodable, Sendable, Equatable {
  public let timezone: String?
  public let slots: [SupportCallbackSlot]
  public let queuePosition: Int?
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    timezone = try values.decodeIfPresent(String.self, forKey: .timezone)
    slots = try values.decodeIfPresent([SupportCallbackSlot].self, forKey: .slots) ?? []
    queuePosition = try values.decodeIfPresent(Int.self, forKey: .queuePosition)
  }
  enum CodingKeys: String, CodingKey {
    case timezone, slots
    case queuePosition = "queue_position"
  }
}

public struct SupportCallJoin: Sendable {
  public let call: SupportCall
  public let media: SupportMediaJoin
}

public struct SupportCallError: Error, Sendable, Equatable {
  public let status: Int
  public let code: String
  public let reason: String?
  public let retryAfterSeconds: Int?
  public let callID: String?
}

struct SupportCallActiveEnvelope: Decodable, Sendable { let call: SupportCall? }
struct SupportCallbackActiveEnvelope: Decodable, Sendable { let callback: SupportCallback? }
struct SupportSilenceWarning: Decodable, Sendable {
  let callID: String
  let secondsLeft: Int
  enum CodingKeys: String, CodingKey {
    case callID = "call_id"
    case secondsLeft = "seconds_left"
  }
}
struct SupportCallMoved: Decodable, Sendable {
  let callID: String
  enum CodingKeys: String, CodingKey { case callID = "call_id" }
}
struct SupportCallSummaryEvent: Decodable, Sendable {
  let callID: String
  let summary: SupportCallSummary
  enum CodingKeys: String, CodingKey {
    case summary
    case callID = "call_id"
  }
}
