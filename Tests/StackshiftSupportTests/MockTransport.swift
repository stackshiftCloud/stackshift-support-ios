import Foundation

@testable import StackshiftSupport

actor MockHTTP {
  typealias Handler = @Sendable (URLRequest) async throws -> (Int, Data)
  var handler: Handler = { _ in (404, Data()) }
  var requests: [URLRequest] = []
  func reset(_ next: @escaping Handler) {
    handler = next
    requests = []
  }
  func respond(_ request: URLRequest) async throws -> (Int, Data) {
    requests.append(request)
    return try await handler(request)
  }
  func count(_ path: String) -> Int { requests.filter { $0.url?.path == path }.count }
  func all() -> [URLRequest] { requests }
}
final class MockURLProtocol: URLProtocol, @unchecked Sendable {
  static let http = MockHTTP()
  var work: Task<Void, Never>?
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func startLoading() {
    work = Task {
      do {
        let (status, data) = try await Self.http.respond(request)
        guard !Task.isCancelled else { return }
        let response = HTTPURLResponse(
          url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
      } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
  }
  override func stopLoading() { work?.cancel() }
}
func testClient(
  storage: SupportSessionStorage = SupportMemorySessionStorage(), scheme: String = "stackshift-support"
) -> StackshiftSupportClient {
  let configuration = URLSessionConfiguration.ephemeral
  configuration.protocolClasses = [MockURLProtocol.self]
  return StackshiftSupportClient(
    apiOrigin: URL(string: "https://support.example.test")!, publishableKey: "test-key",
    transport: URLSession(configuration: configuration), sessionStorage: storage,
    deepLinkScheme: scheme)
}
func json(_ value: String) -> Data { Data(value.utf8) }
let conversationID = "00000000-0000-4000-8000-000000000010"
func messageJSON(_ sequence: Int = 1, body: String = "Hello") -> String {
  """
  {"id":"message-\(sequence)","conversation_id":"\(conversationID)","sequence":\(sequence),"kind":"public","author_type":"staff","body":"\(body)","created_at":"2026-10-09T12:00:00Z","attachments":[]}
  """
}
func requestBody(_ request: URLRequest) -> Data {
  if let body = request.httpBody { return body }
  guard let stream = request.httpBodyStream else { return Data() }
  stream.open()
  defer { stream.close() }
  var result = Data()
  var bytes = [UInt8](repeating: 0, count: 4096)
  while stream.hasBytesAvailable {
    let count = stream.read(&bytes, maxLength: bytes.count)
    if count <= 0 { break }
    result.append(bytes, count: count)
  }
  return result
}
