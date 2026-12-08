import Foundation

public struct SupportSession: Codable, Sendable {
  public let accessToken: String
  public let refreshToken: String
  public let sessionID: String?
  public let accessExpiresAt: String?
  public let absoluteExpiresAt: String?
  public internal(set) var identified: Bool
  public internal(set) var subject: String?
  public init(
    accessToken: String, refreshToken: String, sessionID: String? = nil,
    accessExpiresAt: String? = nil, absoluteExpiresAt: String? = nil, identified: Bool = false,
    subject: String? = nil
  ) {
    self.accessToken = accessToken
    self.refreshToken = refreshToken
    self.sessionID = sessionID
    self.accessExpiresAt = accessExpiresAt
    self.absoluteExpiresAt = absoluteExpiresAt
    self.identified = identified
    self.subject = subject
  }
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    accessToken = try values.decode(String.self, forKey: .accessToken)
    refreshToken = try values.decode(String.self, forKey: .refreshToken)
    sessionID = try values.decodeIfPresent(String.self, forKey: .sessionID)
    accessExpiresAt = try values.decodeIfPresent(String.self, forKey: .accessExpiresAt)
    absoluteExpiresAt = try values.decodeIfPresent(String.self, forKey: .absoluteExpiresAt)
    identified = try values.decodeIfPresent(Bool.self, forKey: .identified) ?? false
    subject = try values.decodeIfPresent(String.self, forKey: .subject)
  }
  enum CodingKeys: String, CodingKey {
    case identified, subject
    case accessToken = "access_token"
    case refreshToken = "refresh_token"
    case sessionID = "session_id"
    case accessExpiresAt = "access_expires_at"
    case absoluteExpiresAt = "absolute_expires_at"
  }
  func usable(at now: Date = Date()) -> Bool {
    guard let absoluteExpiresAt, let expiry = Self.date(absoluteExpiresAt) else { return false }
    return expiry > now
  }
  static func date(_ value: String) -> Date? {
    let whole = value.replacingOccurrences(
      of: #"\.\d+"#, with: "", options: .regularExpression)
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    return formatter.date(from: whole)
  }
  static func unverifiedSubject(_ assertion: String) -> String? {
    let parts = assertion.split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count == 3 else { return nil }
    var encoded = parts[1].replacingOccurrences(of: "-", with: "+")
      .replacingOccurrences(of: "_", with: "/")
    encoded += String(repeating: "=", count: (4 - encoded.count % 4) % 4)
    guard let data = Data(base64Encoded: encoded),
      let claims = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let subject = claims["sub"] as? String, !subject.isEmpty
    else { return nil }
    return subject
  }
}
