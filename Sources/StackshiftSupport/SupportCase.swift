import Foundation

public enum SupportCaseValue: Decodable, Sendable {
  case string(String)
  case number(Double)
  case boolean(Bool)
  public init(from decoder: Decoder) throws {
    let value = try decoder.singleValueContainer()
    if let text = try? value.decode(String.self) {
      self = .string(text)
    } else if let boolean = try? value.decode(Bool.self) {
      self = .boolean(boolean)
    } else {
      self = .number(try value.decode(Double.self))
    }
  }
  public var display: String {
    switch self {
    case .string(let value): value
    case .number(let value): String(value)
    case .boolean(let value): value ? "true" : "false"
    }
  }
}
public struct SupportCaseQuestion: Decodable, Sendable {
  public let fact: String
  public let prompt: [String: String]
}
public struct SupportCase: Decodable, Sendable {
  public let id: String
  public let conversationID: String
  public let state: String
  public let revision: Int
  public let questions: [SupportCaseQuestion]
  public let deadlineAt: String
  public let engineeringStatus: String?
  enum CodingKeys: String, CodingKey {
    case id, state, revision, questions
    case conversationID = "conversation_id"
    case deadlineAt = "deadline_at"
    case engineeringStatus = "engineering_status"
  }
}
public struct SupportCaseConfirmation: Decodable, Identifiable, Sendable {
  public let receiptID: String
  public let revision: Int
  public let operation: String
  public let arguments: [String: SupportCaseValue]
  public let expiresAt: String
  public var id: String { receiptID }
  public var expired: Bool {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let fractional = formatter.date(from: expiresAt)
    formatter.formatOptions = [.withInternetDateTime]
    return (fractional ?? formatter.date(from: expiresAt) ?? .distantPast) <= Date()
  }
  enum CodingKeys: String, CodingKey {
    case revision, operation, arguments
    case receiptID = "receipt_id"
    case expiresAt = "expires_at"
  }
}
public struct SupportCaseResponse: Decodable, Sendable {
  public let currentCase: SupportCase?
  public let confirmations: [SupportCaseConfirmation]
  enum CodingKeys: String, CodingKey {
    case currentCase = "case"
    case confirmations
  }
}
extension StackshiftSupportClient {
  public func caseStatus(conversationID: String, expectedGeneration: Int? = nil) async throws
    -> SupportCaseResponse
  {
    let result: SupportCaseResponse = try await request(
      "GET", "/conversations/\(escape(conversationID))/case", expectedGeneration: expectedGeneration
    )
    guard
      result.currentCase?.conversationID == conversationID
        || (result.currentCase == nil && result.confirmations.isEmpty)
    else { throw SupportError.invalidResponse }
    return result
  }
  public func confirmCaseAction(
    conversationID: String, receiptID: String, revision: Int, expectedGeneration: Int? = nil
  ) async throws {
    guard revision > 0 else { throw SupportError.invalidResponse }
    let _: Empty = try await request(
      "POST", "/conversations/\(escape(conversationID))/case/confirmations/\(escape(receiptID))",
      expectedGeneration: expectedGeneration, revision: revision)
  }
}
extension SupportMessengerStore {
  func refreshCase(_ id: String) async {
    guard !expired, rooms[id]?.casePending == nil else { return }
    let stamp = epoch
    let revision = rooms[id]?.caseRevision ?? 0
    rooms[id, default: SupportRoom()].caseLoading = true
    do {
      let value = try await client.caseStatus(conversationID: id, expectedGeneration: stamp)
      guard await valid(stamp), rooms[id]?.caseRevision == revision else { return }
      rooms[id]?.caseStatus = value
      rooms[id]?.caseError = false
    } catch {
      guard await valid(stamp), rooms[id]?.caseRevision == revision else { return }
      rooms[id]?.caseError = true
      if classify(error) == .denied { rooms[id]?.caseStatus = nil }
    }
    if await valid(stamp) { rooms[id]?.caseLoading = false }
  }
  func confirmCase(_ id: String, _ confirmation: SupportCaseConfirmation) async {
    guard !expired, rooms[id]?.casePending == nil, rooms[id]?.caseError == false,
      !confirmation.expired,
      rooms[id]?.caseStatus?.confirmations.contains(where: {
        $0.receiptID == confirmation.receiptID && $0.revision == confirmation.revision
      }) == true
    else { return }
    let stamp = epoch
    rooms[id]?.caseRevision += 1
    rooms[id]?.casePending = confirmation.receiptID
    rooms[id]?.caseConfirmed = false
    do {
      try await client.confirmCaseAction(
        conversationID: id, receiptID: confirmation.receiptID,
        revision: confirmation.revision, expectedGeneration: stamp)
      guard await valid(stamp) else { return }
      rooms[id]?.caseConfirmed = true
    } catch {
      guard await valid(stamp) else { return }
      rooms[id]?.caseError = true
    }
    rooms[id]?.casePending = nil
    rooms[id]?.caseLoading = false
    if rooms[id]?.caseError == false { await refreshCase(id) }
  }
}
