import Foundation

public protocol SupportCallsAuthorizing: Sendable {
  var apiOrigin: URL { get }
  var pathPrefix: String { get }
  func accessToken(forceRefresh: Bool) async throws -> String
}

extension SupportCallsAuthorizing {
  public var pathPrefix: String { "/support/native/v1" }
}

public struct SupportCallsTokenAuth: SupportCallsAuthorizing {
  public let apiOrigin: URL
  public let pathPrefix: String
  private let provider: @Sendable (Bool) async throws -> String

  public init(
    apiOrigin: URL, pathPrefix: String = "/support/native/v1",
    accessToken: @escaping @Sendable (_ forceRefresh: Bool) async throws -> String
  ) {
    self.apiOrigin = apiOrigin
    self.pathPrefix = pathPrefix
    self.provider = accessToken
  }

  public func accessToken(forceRefresh: Bool) async throws -> String {
    try await provider(forceRefresh)
  }
}

struct SupportCallsHeaderAuth: SupportCallsAuthorizing {
  let apiOrigin: URL
  let pathPrefix: String
  let fallback: SupportCallsAuthorizing?
  init(baseURL: URL, fallback: SupportCallsAuthorizing? = nil) {
    self.fallback = fallback
    apiOrigin = baseURL
    var path = baseURL.path
    while path.hasSuffix("/") { path.removeLast() }
    pathPrefix = path
  }
  func accessToken(forceRefresh: Bool) async throws -> String {
    guard let fallback else { throw CallMediaError.http(401, "session_required") }
    return try await fallback.accessToken(forceRefresh: forceRefresh)
  }
}

struct CallsAPI: Sendable {
  typealias HeaderProvider = @Sendable () async -> [String: String]
  let auth: SupportCallsAuthorizing
  let transport: URLSession
  let headers: HeaderProvider?

  init(auth: SupportCallsAuthorizing, transport: URLSession, headers: HeaderProvider? = nil) {
    self.auth = auth
    self.transport = transport
    self.headers = headers
  }

  init(api: CallMediaAPI, transport: URLSession = .shared, fallback: SupportCallsAuthorizing? = nil) {
    self.init(
      auth: SupportCallsHeaderAuth(baseURL: api.baseURL, fallback: fallback), transport: transport,
      headers: api.headers)
  }

  static func authorizes(_ headers: [String: String]) -> Bool {
    headers.keys.contains { $0.lowercased() == "authorization" }
  }

  func url(_ path: String) throws -> URL {
    let origin = auth.apiOrigin
    let local =
      origin.scheme == "http" && ["localhost", "127.0.0.1", "[::1]"].contains(origin.host ?? "")
    guard origin.scheme == "https" || local, origin.host != nil,
      let url = URL(string: auth.pathPrefix + path, relativeTo: origin)?.absoluteURL
    else { throw CallMediaError.http(0, "invalid_origin") }
    return url
  }

  func request(
    _ method: String, _ path: String, body: [String: Any]? = nil, token: String,
    headers extra: [String: String] = [:]
  ) throws -> URLRequest {
    var request = URLRequest(url: try url(path), timeoutInterval: 30)
    request.httpMethod = method
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    if !Self.authorizes(extra) { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
    for (name, value) in extra { request.setValue(value, forHTTPHeaderField: name) }
    if let body {
      request.httpBody = try JSONSerialization.data(withJSONObject: body)
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    return request
  }

  func send(_ method: String, _ path: String, body: [String: Any]? = nil) async throws -> Data {
    var token: String?
    for attempt in 0..<2 {
      let extra = await headers?() ?? [:]
      let provided = Self.authorizes(extra)
      if !provided, token == nil || attempt > 0 {
        token = try await auth.accessToken(forceRefresh: attempt > 0)
      }
      let (data, response) = try await transport.data(
        for: request(method, path, body: body, token: token ?? "", headers: extra))
      guard let http = response as? HTTPURLResponse else { throw CallMediaError.http(0, "invalid_response") }
      if http.statusCode == 401, attempt == 0 { continue }
      guard (200..<300).contains(http.statusCode) else {
        let code = Self.errorCode(data)
        if http.statusCode == 503, code == "media_track_not_ready" {
          throw CallMediaError.trackNotReady(
            retryAfterSeconds: Self.retryAfter(data, header: http.value(forHTTPHeaderField: "Retry-After")))
        }
        throw CallMediaError.http(http.statusCode, code)
      }
      return data
    }
    throw CallMediaError.http(401, "session_required")
  }

  func decode<T: Decodable>(_ type: T.Type, _ method: String, _ path: String, body: [String: Any]? = nil)
    async throws -> T
  {
    let data = try await send(method, path, body: body)
    do { return try JSONDecoder().decode(T.self, from: data) } catch {
      throw CallMediaError.http(200, "invalid_response")
    }
  }

  static func errorCode(_ data: Data) -> String {
    ((try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? [String: Any])?[
      "code"] as? String ?? "request_failed"
  }

  static func retryAfter(_ data: Data, header: String?) -> Int {
    let details =
      ((try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? [String: Any])?["details"]
      as? [String: Any]
    if let seconds = details?["retry_after_seconds"] as? Int, seconds > 0 { return seconds }
    if let header, let seconds = Int(header.trimmingCharacters(in: .whitespaces)), seconds > 0 { return seconds }
    return 1
  }

  static func segment(_ value: String) -> String {
    value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
  }
}
