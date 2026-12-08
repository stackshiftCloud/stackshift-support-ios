import Foundation

public struct SupportConversationRecord: Decodable, Identifiable, Sendable {
  public let id: String
  public let state: String
  public let createdAt: String
  public let lastActivityAt: String
  enum CodingKeys: String, CodingKey {
    case id, state
    case createdAt = "created_at"
    case lastActivityAt = "last_activity_at"
  }
}
public struct SupportConversation: Decodable, Identifiable, Sendable {
  public let id: String
  public let state: String
  public let unreadCount: Int
  public let lastActivityAt: String
  public let lastMessagePreview: String?
  public let lastMessageAuthorType: String?
  public let lastMessageAuthorName: String?
  public let lastMessageAIGenerated: Bool?
  public let title: String?
  public let staffReadSequence: Int?
  public let aiState: String?
  public let handover: SupportHandover?
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    id = try values.decode(String.self, forKey: .id)
    state = try values.decode(String.self, forKey: .state)
    unreadCount = try values.decode(Int.self, forKey: .unreadCount)
    lastActivityAt = try values.decode(String.self, forKey: .lastActivityAt)
    lastMessagePreview = try values.decodeIfPresent(String.self, forKey: .lastMessagePreview)
    lastMessageAuthorType = try values.decodeIfPresent(String.self, forKey: .lastMessageAuthorType)
    lastMessageAuthorName = try? values.decodeIfPresent(String.self, forKey: .lastMessageAuthorName)
    lastMessageAIGenerated = try? values.decodeIfPresent(Bool.self, forKey: .lastMessageAIGenerated)
    title = (try? values.decodeIfPresent(String.self, forKey: .title)).flatMap {
      $0?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? $0 : nil
    }
    staffReadSequence = try? values.decodeIfPresent(Int.self, forKey: .staffReadSequence)
    aiState = try? values.decodeIfPresent(String.self, forKey: .aiState)
    handover = try? values.decodeIfPresent(SupportHandover.self, forKey: .handover)
  }
  enum CodingKeys: String, CodingKey {
    case id, state, handover, title
    case unreadCount = "unread_count"
    case lastActivityAt = "last_activity_at"
    case lastMessagePreview = "last_message_preview"
    case lastMessageAuthorType = "last_message_author_type"
    case lastMessageAuthorName = "last_message_author_name"
    case lastMessageAIGenerated = "last_message_ai_generated"
    case staffReadSequence = "staff_read_sequence"
    case aiState = "ai_state"
  }
}
public struct SupportMessage: Decodable, Identifiable, Sendable {
  public let id: String
  public let conversationID: String
  public let sequence: Int
  public let kind: String
  public let authorType: String
  public let authorID: String?
  public let body: String?
  public let createdAt: String
  public let redactedAt: String?
  public let aiGenerated: Bool?
  public let systemEvent: String?
  public let attachments: [SupportAttachment]?
  public let aiChecks: [SupportAICheck]?
  enum CodingKeys: String, CodingKey {
    case id, sequence, kind, body, attachments
    case aiChecks = "ai_checks"
    case conversationID = "conversation_id"
    case authorType = "author_type"
    case authorID = "author_id"
    case createdAt = "created_at"
    case redactedAt = "redacted_at"
    case aiGenerated = "ai_generated"
    case systemEvent = "system_event"
  }
}
public struct CreatedConversation: Decodable, Sendable {
  public let conversation: SupportConversationRecord
  public let message: SupportMessage
}
public struct SupportConversationPage: Decodable, Sendable {
  public let items: [SupportConversation]
  public let nextCursor: String?
  public let totalUnreadCount: Int
  enum CodingKeys: String, CodingKey {
    case items
    case nextCursor = "next_cursor"
    case totalUnreadCount = "total_unread_count"
  }
}
public struct SupportMessagePage: Decodable, Sendable {
  public let items: [SupportMessage]
  public let previousSequence: Int?
  public let nextSequence: Int?
  enum CodingKeys: String, CodingKey {
    case items
    case previousSequence = "previous_sequence"
    case nextSequence = "next_sequence"
  }
}
public struct SupportAttachment: Decodable, Identifiable, Sendable {
  public let id: String
  public let filename: String
  public let state: String
  public let byteSize: Int
  public let declaredContentType: String
  enum CodingKeys: String, CodingKey {
    case id, filename, state
    case byteSize = "byte_size"
    case declaredContentType = "declared_content_type"
  }
}
public struct AttachmentReservation: Decodable, Sendable {
  public let id: String
  public let state: String
  public let expiresAt: String
  public let upload: SupportUpload
  enum CodingKeys: String, CodingKey {
    case id, state, upload
    case expiresAt = "expires_at"
  }
}
public struct SupportUpload: Decodable, Sendable {
  public let url: URL
  public let method: String
  public let headers: [String: [String]]
}
public struct SupportTicket: Decodable, Identifiable, Sendable {
  public let id: String
  public let subject: String
  public let statusCategory: String
  enum CodingKeys: String, CodingKey {
    case id, subject
    case statusCategory = "status_category"
  }
}
struct SupportItems<Item: Decodable & Sendable>: Decodable, Sendable { let items: [Item] }
public struct SupportVisitorProfile: Decodable, Sendable {
  public let displayName: String?
  public let email: String?
  public let emailVerified: Bool
  public let identified: Bool
  enum CodingKeys: String, CodingKey {
    case email, identified
    case displayName = "display_name"
    case emailVerified = "email_verified"
  }
}
public struct Empty: Codable, Sendable { public init() {} }
public enum SupportError: Error, Sendable, Equatable {
  case sessionRequired, destroyed, invalidResponse, attachmentNotReady, cancelled
  case http(Int, String)
  public var definitivelyRejected: Bool {
    if case .http(let status, _) = self { return [400, 404, 413, 422].contains(status) }
    return false
  }
  public var sessionExpired: Bool {
    if case .http(let status, _) = self { return status == 401 }
    return self == .sessionRequired || self == .destroyed
  }
}

public enum SupportAttachmentPolicy {
  public static let maximumBytes = 10 * 1024 * 1024
  public static let maximumVoiceBytes = 20 * 1024 * 1024
  public static let voiceContentTypes = ["audio/mp4"]
  public static let contentTypes = [
    "image/jpeg", "image/png", "image/webp", "application/pdf", "text/plain", "video/mp4",
    "video/quicktime", "video/webm",
  ]
}
