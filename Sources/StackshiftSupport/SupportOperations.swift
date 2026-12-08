import CryptoKit
import Foundation

extension StackshiftSupportClient {
  public func conversationPage(cursor: String? = nil, limit: Int = 50) async throws
    -> SupportConversationPage
  {
    var path = "/conversations?limit=\(min(100, max(1, limit)))"
    if let cursor { path += "&cursor=\(escape(cursor))" }
    return try await request("GET", path)
  }
  public func conversations() async throws -> [SupportConversation] {
    try await conversationPage().items
  }
  public func conversation(id: String) async throws -> SupportConversation {
    try await request("GET", "/conversations/\(escape(id))")
  }
  public func createConversation(
    body: String, idempotencyKey: String, attachmentIDs: [String] = [],
    expectedGeneration: Int? = nil
  )
    async throws -> CreatedConversation
  {
    try await request(
      "POST", "/conversations", body: ["body": body, "attachment_ids": attachmentIDs],
      idempotencyKey: idempotencyKey, expectedGeneration: expectedGeneration)
  }
  public func messagePage(
    conversationID: String, before: Int? = nil, after: Int? = nil, limit: Int = 50,
    locale: SupportLocale? = nil
  ) async throws -> SupportMessagePage {
    guard before == nil || after == nil else { throw SupportError.http(400, "invalid_pagination") }
    var path = "/conversations/\(escape(conversationID))/messages?limit=\(min(100, max(1, limit)))"
    if let before { path += "&before_sequence=\(before)" }
    if let after { path += "&after_sequence=\(after)" }
    if let locale { path += "&locale=\(locale.rawValue)" }
    return try await request("GET", path)
  }
  public func messages(conversationID: String) async throws -> [SupportMessage] {
    try await messagePage(conversationID: conversationID).items
  }
  public func send(
    conversationID: String, body: String, idempotencyKey: String, attachmentIDs: [String] = [],
    expectedGeneration: Int? = nil
  ) async throws -> SupportMessage {
    try await request(
      "POST", "/conversations/\(escape(conversationID))/messages",
      body: ["body": body, "attachment_ids": attachmentIDs], idempotencyKey: idempotencyKey,
      expectedGeneration: expectedGeneration)
  }
  public func markRead(conversationID: String, sequence: Int, expectedGeneration: Int? = nil)
    async throws
  {
    let _: Empty = try await request(
      "PUT", "/conversations/\(escape(conversationID))/read-position", body: ["sequence": sequence],
      expectedGeneration: expectedGeneration)
  }
  public func tickets() async throws -> [SupportTicket] {
    let result: SupportItems<SupportTicket> = try await request("GET", "/tickets")
    return result.items
  }
  public func createTicket(values: [String: Any], idempotencyKey: String) async throws
    -> SupportTicket
  {
    try await request("POST", "/tickets", body: values, idempotencyKey: idempotencyKey)
  }
  public func replyToTicket(
    ticketID: String, body: String, idempotencyKey: String, attachmentIDs: [String] = []
  ) async throws {
    let _: Empty = try await request(
      "POST", "/tickets/\(escape(ticketID))/replies",
      body: ["body": body, "attachment_ids": attachmentIDs], idempotencyKey: idempotencyKey)
  }
  public func profile() async throws -> SupportVisitorProfile {
    try await request("GET", "/profile")
  }
  public func setProfile(displayName: String? = nil, email: String? = nil) async throws
    -> SupportVisitorProfile
  {
    let name = displayName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let address = email?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    guard !name.isEmpty || !address.isEmpty else { throw SupportError.http(422, "invalid_input") }
    var body: [String: Any] = [:]
    if !name.isEmpty { body["display_name"] = name }
    if !address.isEmpty { body["email"] = address }
    if let timezone = supportDeviceTimezone() { body["timezone"] = timezone }
    return try await request("PUT", "/profile", body: body)
  }
  public func registerPush(deviceToken: String, bundleID: String) async throws {
    let _: Empty = try await request(
      "PUT", "/devices", body: ["platform": "ios", "app_id": bundleID, "token": deviceToken])
  }
  public func reserveAttachment(
    filename: String, contentType: String, byteSize: Int, sha256: String, voice: Bool = false,
    expectedGeneration: Int? = nil
  ) async throws -> AttachmentReservation {
    let limit = voice ? SupportAttachmentPolicy.maximumVoiceBytes : SupportAttachmentPolicy.maximumBytes
    let types = voice ? SupportAttachmentPolicy.voiceContentTypes : SupportAttachmentPolicy.contentTypes
    guard byteSize > 0, byteSize <= limit, types.contains(contentType)
    else { throw SupportError.attachmentNotReady }
    var body: [String: Any] = [
      "filename": filename, "content_type": contentType, "byte_size": byteSize, "sha256": sha256,
    ]
    if voice { body["source_channel"] = "ios" }
    return try await request(
      "POST", voice ? "/audio" : "/attachments", body: body, expectedGeneration: expectedGeneration)
  }
  public func uploadAttachment(
    _ reservation: AttachmentReservation, data: Data, expectedGeneration: Int? = nil
  ) async throws {
    let upload = reservation.upload
    guard upload.url.scheme == "https", upload.method.uppercased() == "PUT"
    else { throw SupportError.invalidResponse }
    var request = URLRequest(url: upload.url, timeoutInterval: 120)
    request.httpMethod = upload.method
    request.httpBody = data
    for (name, values) in upload.headers {
      request.setValue(values.joined(separator: ","), forHTTPHeaderField: name)
    }
    // Presigned storage requests never receive the customer bearer token.
    let (_, response) = try await execute(request, generation: expectedGeneration ?? generation)
    guard (200..<300).contains(response.statusCode) else {
      throw SupportError.http(response.statusCode, "upload_failed")
    }
  }
  public func completeAttachment(id: String, voice: Bool = false, expectedGeneration: Int? = nil)
    async throws
  {
    let _: Empty = try await request(
      "POST", "/\(voice ? "audio" : "attachments")/\(escape(id))/complete", body: [:],
      expectedGeneration: expectedGeneration)
  }
  public func attachmentStatus(id: String, expectedGeneration: Int? = nil) async throws
    -> SupportAttachment
  {
    try await request(
      "GET", "/attachments/\(escape(id))/status", expectedGeneration: expectedGeneration)
  }
  public func downloadAttachment(id: String) async throws -> Data {
    try await response("GET", "/attachments/\(escape(id))")
  }
  public func attach(
    data: Data, filename: String, contentType: String, voice: Bool = false,
    expectedGeneration: Int? = nil
  ) async throws
    -> SupportAttachment
  {
    let stamp = expectedGeneration ?? generation
    try validate(stamp)
    let checksum = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    let reservation = try await reserveAttachment(
      filename: filename, contentType: contentType, byteSize: data.count, sha256: checksum,
      voice: voice, expectedGeneration: stamp)
    try validate(stamp)
    try await uploadAttachment(reservation, data: data, expectedGeneration: stamp)
    try validate(stamp)
    try await completeAttachment(id: reservation.id, voice: voice, expectedGeneration: stamp)
    for _ in 0..<60 {
      try validate(stamp)
      let file = try await attachmentStatus(id: reservation.id, expectedGeneration: stamp)
      if file.state == "ready" { return file }
      if file.state == "rejected" || file.state == "deleted" {
        throw SupportError.attachmentNotReady
      }
      try await Task.sleep(for: .seconds(2))
    }
    throw SupportError.attachmentNotReady
  }
}
