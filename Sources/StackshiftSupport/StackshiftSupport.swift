import Foundation

public actor StackshiftSupportClient {
    nonisolated let callBridge = SupportCallBridge()
  let origin: URL
  let publishableKey: String
  let transport: URLSession
  let sessionStorage: SupportSessionStorage
  let deepLinkScheme: String
  nonisolated let navigation = SupportNavigationIntent()
  var session: SupportSession?
  var managed = false
  var eventCursor: String?
  var generation = 0
  var destroyed = false
  var refreshTask: Task<SupportSession, Error>?
  var transfers: [UUID: Task<(Data, URLResponse), Error>] = [:]
  var observers: [UUID: AsyncStream<Int>.Continuation] = [:]

  public init(
    apiOrigin: URL, publishableKey: String, transport: URLSession = .shared,
    sessionStorage: SupportSessionStorage = SupportKeychainSessionStorage(),
    deepLinkScheme: String = SupportDeepLink.legacyScheme
  ) {
    self.origin = apiOrigin
    self.publishableKey = publishableKey
    self.transport = transport
    self.sessionStorage = sessionStorage
    self.deepLinkScheme = deepLinkScheme
  }
  public func currentSession() -> SupportSession? { session }
  public func sessionGeneration() -> Int { generation }
  public func sessionChanges() -> AsyncStream<Int> {
    let id = UUID()
    return AsyncStream { continuation in
      observers[id] = continuation
      continuation.yield(generation)
      continuation.onTermination = { _ in Task { await self.removeObserver(id) } }
    }
  }
  private func removeObserver(_ id: UUID) { observers.removeValue(forKey: id) }
  func invalidate() {
    generation += 1
    session = nil
    managed = false
    eventCursor = nil
    refreshTask?.cancel()
    refreshTask = nil
    for transfer in transfers.values { transfer.cancel() }
    transfers.removeAll()
    for observer in observers.values { observer.yield(generation) }
  }
  public func restore(_ session: SupportSession) {
    guard !destroyed else { return }
    invalidate()
    forgetStoredSession()
    self.session = session
  }
  public func destroy() {
    invalidate()
    forgetStoredSession()
    destroyed = true
    for observer in observers.values { observer.finish() }
    observers.removeAll()
  }
  public func logout() async {
    let old = session
    invalidate()
    forgetStoredSession()
    guard let old, !destroyed else { return }
    var request = try? endpoint("POST", "/sessions/logout", body: [:])
    request?.setValue("Bearer \(old.accessToken)", forHTTPHeaderField: "Authorization")
    if let request { _ = try? await execute(request, generation: generation) }
  }
  public func startAnonymous() async throws -> SupportSession {
    if let stored = try reuseStoredSession(subject: nil) { return stored }
    return try await start(kind: "anonymous", values: [:], subject: nil)
  }
  public func identify(assertion: String) async throws -> SupportSession {
    let subject = SupportSession.unverifiedSubject(assertion)
    if subject != nil, let stored = try reuseStoredSession(subject: subject) { return stored }
    return try await start(kind: "identified", values: ["assertion": assertion], subject: subject)
  }
  private func start(kind: String, values: [String: Any], subject: String?) async throws
    -> SupportSession
  {
    guard !destroyed else { throw SupportError.destroyed }
    invalidate()
    let stamp = generation
    var body = values
    body["publishable_key"] = publishableKey
    if let timezone = supportDeviceTimezone() { body["timezone"] = timezone }
    var value: SupportSession = try await request(
      "POST", "/sessions/\(kind)", body: body, authenticated: false)
    try validate(stamp)
    value.identified = kind == "identified"
    value.subject = value.identified ? subject : nil
    persist(value)
    session = value
    managed = true
    for observer in observers.values { observer.yield(generation) }
    return value
  }
  public func refresh() async throws -> SupportSession {
    let stamp = generation
    guard !destroyed else { throw SupportError.destroyed }
    guard let current = session else { throw SupportError.sessionRequired }
    if let refreshTask {
      let value = try await refreshTask.value
      try validate(stamp)
      session = value
      return value
    }
    let task = Task<SupportSession, Error> {
      var body: [String: Any] = ["refresh_token": current.refreshToken]
      if let timezone = supportDeviceTimezone() { body["timezone"] = timezone }
      var value: SupportSession = try await self.request(
        "POST", "/sessions/refresh", body: body, authenticated: false)
      try self.validate(stamp)
      value.identified = current.identified
      value.subject = current.subject
      if self.managed { self.persist(value) }
      self.session = value
      for observer in self.observers.values { observer.yield(self.generation) }
      return value
    }
    refreshTask = task
    do {
      let value = try await task.value
      try validate(stamp)
      session = value
      refreshTask = nil
      return value
    } catch {
      if generation == stamp {
        refreshTask = nil
        if let failure = error as? SupportError, failure.sessionExpired { expireSession() }
      }
      throw error
    }
  }
  func validate(_ stamp: Int) throws {
    try Task.checkCancellation()
    guard !destroyed else { throw SupportError.destroyed }
    guard generation == stamp else { throw SupportError.cancelled }
  }
  func endpoint(_ method: String, _ path: String, body: [String: Any]? = nil) throws -> URLRequest {
    let local =
      origin.scheme == "http" && ["localhost", "127.0.0.1", "[::1]"].contains(origin.host ?? "")
    guard origin.scheme == "https" || local, origin.host != nil, origin.user == nil,
      origin.password == nil, origin.query == nil, origin.fragment == nil,
      origin.path.isEmpty || origin.path == "/"
    else { throw SupportError.invalidResponse }
    guard let url = URL(string: "/support/native/v1\(path)", relativeTo: origin)?.absoluteURL else {
      throw SupportError.invalidResponse
    }
    var request = URLRequest(url: url, timeoutInterval: 30)
    request.httpMethod = method
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    if let body {
      request.httpBody = try JSONSerialization.data(withJSONObject: body)
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    return request
  }
  func execute(_ request: URLRequest, generation stamp: Int) async throws -> (Data, HTTPURLResponse)
  {
    try validate(stamp)
    let id = UUID()
    let transport = transport
    let task = Task { try await transport.data(for: request) }
    transfers[id] = task
    defer { transfers.removeValue(forKey: id) }
    let (data, response) = try await withTaskCancellationHandler(
      operation: { try await task.value }, onCancel: { task.cancel() })
    try validate(stamp)
    guard let http = response as? HTTPURLResponse else { throw SupportError.invalidResponse }
    return (data, http)
  }
  func request<T: Decodable & Sendable>(
    _ method: String, _ path: String, body: [String: Any]? = nil,
    idempotencyKey: String? = nil, authenticated: Bool = true, retry: Bool = true,
    expectedGeneration: Int? = nil, revision: Int? = nil, detailed: Bool = false
  ) async throws -> T {
    let data = try await response(
      method, path, body: body, idempotencyKey: idempotencyKey, authenticated: authenticated,
      retry: retry, expectedGeneration: expectedGeneration, revision: revision, detailed: detailed)
    if T.self == Empty.self { return Empty() as! T }
    return try JSONDecoder().decode(T.self, from: data)
  }
  func response(
    _ method: String, _ path: String, body: [String: Any]? = nil, idempotencyKey: String? = nil,
    authenticated: Bool = true, retry: Bool = true, expectedGeneration: Int? = nil, revision: Int? = nil,
    detailed: Bool = false
  ) async throws -> Data {
    let stamp = expectedGeneration ?? generation
    try validate(stamp)
    var request = try endpoint(method, path, body: body)
    let access = session?.accessToken
    if authenticated {
      guard let access else { throw SupportError.sessionRequired }
      request.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization")
    }
    if let idempotencyKey {
      request.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key")
    }
    if let revision { request.setValue(String(revision), forHTTPHeaderField: "If-Match") }
    let (data, http) = try await execute(request, generation: stamp)
    if http.statusCode == 401, authenticated, retry {
      if session?.accessToken == access { _ = try await refresh() }
      try validate(stamp)
      return try await response(
        method, path, body: body, idempotencyKey: idempotencyKey, retry: false,
        expectedGeneration: stamp, revision: revision, detailed: detailed)
    }
    guard (200..<300).contains(http.statusCode) else {
      let failure =
        (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? [String: Any]
      let code = failure?["code"] as? String ?? "request_failed"
      if http.statusCode == 401, authenticated { expireSession() }
      if detailed, http.statusCode != 401 {
        let details = failure?["details"] as? [String: Any]
        throw SupportCallError(
          status: http.statusCode, code: code, reason: details?["reason"] as? String,
          retryAfterSeconds: (details?["retry_after_seconds"] as? NSNumber)?.intValue,
          callID: details?["call_id"] as? String)
      }
      throw SupportError.http(http.statusCode, code)
    }
    return data
  }
  func escape(_ value: String) -> String {
    value.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? ""
  }
}

func supportDeviceTimezone() -> String? {
  let identifier = TimeZone.current.identifier
  return identifier.isEmpty ? nil : identifier
}
