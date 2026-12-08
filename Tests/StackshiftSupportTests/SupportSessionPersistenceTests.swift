import XCTest

@testable import StackshiftSupport

func storedSessionJSON(
  access: String = "stored-access", refresh: String = "stored-refresh",
  expires: String = "2099-01-01T00:00:00.123456789Z", identified: Bool = false,
  subject: String? = nil
) -> String {
  let sub = subject.map { "\"\($0)\"" } ?? "null"
  return "{\"session_id\":\"s-1\",\"access_token\":\"\(access)\",\"refresh_token\":\"\(refresh)\",\"access_expires_at\":\"2099-01-01T00:00:00Z\",\"absolute_expires_at\":\"\(expires)\",\"identified\":\(identified),\"subject\":\(sub)}"
}
private func assertion(_ subject: String) -> String {
  let claims = Data("{\"sub\":\"\(subject)\",\"exp\":4102444800}".utf8).base64EncodedString()
    .replacingOccurrences(of: "=", with: "").replacingOccurrences(of: "+", with: "-")
    .replacingOccurrences(of: "/", with: "_")
  return "eyJhbGciOiJIUzI1NiJ9.\(claims).signature"
}
private actor Issuer {
  var issued = 0
  func handle(_ request: URLRequest) -> (Int, Data) {
    let path = request.url!.path
    if path.hasSuffix("/sessions/refresh") {
      let body = String(decoding: requestBody(request), as: UTF8.self)
      guard body.contains("\"refresh-\(issued)\"") else {
        return (401, json(#"{"error":{"code":"refresh_replayed"}}"#))
      }
    }
    guard path.contains("/sessions/") else { return (200, json("{}")) }
    issued += 1
    return (
      200,
      json(
        "{\"session_id\":\"s-\(issued)\",\"access_token\":\"access-\(issued)\",\"refresh_token\":\"refresh-\(issued)\",\"access_expires_at\":\"2099-01-01T00:00:00.5Z\",\"refresh_expires_at\":\"2099-01-01T00:00:00Z\",\"absolute_expires_at\":\"2099-01-02T00:00:00.123456789Z\"}"
      )
    )
  }
}

final class SupportSessionPersistenceTests: XCTestCase {
  private func stored(_ storage: SupportMemorySessionStorage, _ client: StackshiftSupportClient)
    async throws -> SupportSession?
  {
    guard let text = storage.read(client.storageKey) else { return nil }
    return try JSONDecoder().decode(SupportSession.self, from: Data(text.utf8))
  }
  private func reset() async -> Issuer {
    let issuer = Issuer()
    await MockURLProtocol.http.reset { await issuer.handle($0) }
    return issuer
  }

  func testAnonymousSessionPersistsAndRestoresWithoutNetwork() async throws {
    _ = await reset()
    let storage = SupportMemorySessionStorage()
    let first = testClient(storage: storage)
    let created = try await first.startAnonymous()
    let key = first.storageKey
    XCTAssertEqual(key, "stackshift.support.session:https://support.example.test:test-key")
    let saved = try await stored(storage, first)
    XCTAssertEqual(saved?.refreshToken, created.refreshToken)
    XCTAssertEqual(created.sessionID, "s-1")
    let relaunched = testClient(storage: storage)
    let restored = try await relaunched.startAnonymous()
    XCTAssertEqual(restored.accessToken, "access-1")
    let starts = await MockURLProtocol.http.count("/support/native/v1/sessions/anonymous")
    XCTAssertEqual(starts, 1)
  }

  func testExpiredStoredSessionIsDeletedAndReplaced() async throws {
    _ = await reset()
    let storage = SupportMemorySessionStorage()
    let client = testClient(storage: storage)
    storage.write(client.storageKey, storedSessionJSON(expires: "2020-01-01T00:00:00.123456789Z"))
    let restored = await client.restoreStoredSession()
    XCTAssertNil(restored)
    XCTAssertNil(storage.read(client.storageKey))
    let session = try await client.startAnonymous()
    XCTAssertEqual(session.accessToken, "access-1")
  }

  func testRefreshRotationIsSingleFlightAndPersistedBeforeUse() async throws {
    _ = await reset()
    let storage = SupportMemorySessionStorage()
    let client = testClient(storage: storage)
    _ = try await client.identify(assertion: assertion("user-1"))
    async let first = client.refresh()
    async let second = client.refresh()
    let (a, b) = try await (first, second)
    XCTAssertEqual(a.refreshToken, "refresh-2")
    XCTAssertEqual(b.refreshToken, "refresh-2")
    let refreshes = await MockURLProtocol.http.count("/support/native/v1/sessions/refresh")
    XCTAssertEqual(refreshes, 1)
    let saved = try await stored(storage, client)
    XCTAssertEqual(saved?.refreshToken, "refresh-2")
    XCTAssertEqual(saved?.identified, true)
    XCTAssertEqual(saved?.subject, "user-1")
    let relaunched = testClient(storage: storage)
    _ = try await relaunched.identify(assertion: assertion("user-1"))
    let rotated = try await relaunched.refresh()
    XCTAssertEqual(rotated.refreshToken, "refresh-3")
  }

  func testRejectedRefreshClearsStoredSession() async throws {
    _ = await reset()
    let storage = SupportMemorySessionStorage()
    let client = testClient(storage: storage)
    storage.write(client.storageKey, storedSessionJSON())
    _ = await client.restoreStoredSession()
    do {
      _ = try await client.refresh()
      XCTFail("Replayed refresh token must fail")
    } catch {}
    let session = await client.currentSession()
    XCTAssertNil(session)
    XCTAssertNil(storage.read(client.storageKey))
  }

  func testLogoutDestroyAndHostRestoreClearStorage() async throws {
    _ = await reset()
    let storage = SupportMemorySessionStorage()
    let client = testClient(storage: storage)
    _ = try await client.startAnonymous()
    await client.logout()
    XCTAssertNil(storage.read(client.storageKey))
    _ = try await client.startAnonymous()
    await client.restore(SupportSession(accessToken: "host", refreshToken: "host-refresh"))
    XCTAssertNil(storage.read(client.storageKey))
    _ = try await client.startAnonymous()
    XCTAssertNotNil(storage.read(client.storageKey))
    await client.destroy()
    XCTAssertNil(storage.read(client.storageKey))
  }

  func testIdentifyReusesOnlySameSubject() async throws {
    _ = await reset()
    let storage = SupportMemorySessionStorage()
    _ = try await testClient(storage: storage).identify(assertion: assertion("user-1"))
    let same = try await testClient(storage: storage).identify(assertion: assertion("user-1"))
    XCTAssertEqual(same.accessToken, "access-1")
    let anonymous = try await testClient(storage: storage).startAnonymous()
    XCTAssertEqual(anonymous.accessToken, "access-2")
    let other = try await testClient(storage: storage).identify(assertion: assertion("user-2"))
    XCTAssertEqual(other.accessToken, "access-3")
    XCTAssertEqual(other.subject, "user-2")
    let opaque = try await testClient(storage: storage).identify(assertion: "not-a-jwt")
    XCTAssertEqual(opaque.accessToken, "access-4")
    let identified = await MockURLProtocol.http.count("/support/native/v1/sessions/identified")
    XCTAssertEqual(identified, 3)
  }
}
