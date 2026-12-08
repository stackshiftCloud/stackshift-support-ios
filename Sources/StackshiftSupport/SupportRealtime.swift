import Foundation

public struct SupportEventConnection: Sendable {
  public let status: Int
  public let chunks: AsyncThrowingStream<Data, Error>
  public init(status: Int, chunks: AsyncThrowingStream<Data, Error>) {
    self.status = status
    self.chunks = chunks
  }
}
public typealias SupportEventConnector = @Sendable (URLRequest) async throws -> SupportEventConnection

struct SupportRealtimeSettings: Sendable {
  var connector: SupportEventConnector
  var fallbackInterval: Duration = .seconds(30)
  var backoffBase: Duration = .seconds(1)
  var backoffCap: Duration = .seconds(30)
  func backoff(_ attempt: Int) -> Duration {
    let delay = min(backoffCap, backoffBase * (1 << min(max(attempt - 1, 0), 16)))
    return delay * Double.random(in: 0.5...1)
  }
  static func connector(_ transport: URLSession) -> SupportEventConnector {
    { request in
      let (bytes, response) = try await transport.bytes(for: request)
      let status = (response as? HTTPURLResponse)?.statusCode ?? 0
      let chunks = AsyncThrowingStream<Data, Error> { continuation in
        let task = Task {
          do {
            var line = Data()
            for try await byte in bytes {
              line.append(byte)
              guard byte == 10 else { continue }
              continuation.yield(line)
              line.removeAll(keepingCapacity: true)
            }
            continuation.finish()
          } catch { continuation.finish(throwing: error) }
        }
        continuation.onTermination = { _ in task.cancel() }
      }
      return SupportEventConnection(status: status, chunks: chunks)
    }
  }
}

struct SupportLiveTarget: Hashable {
  let conversationID: String?
}

enum SupportStreamEnd {
  case failed, reconnect, resync
  case unauthorized(String)
}

extension StackshiftSupportClient {
  func eventRequest() -> (request: URLRequest, generation: Int, access: String)? {
    guard !destroyed, let access = session?.accessToken,
      var request = try? endpoint("GET", "/events")
    else { return nil }
    request.timeoutInterval = 90
    request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
    request.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization")
    if let eventCursor { request.setValue(eventCursor, forHTTPHeaderField: "Last-Event-ID") }
    return (request, generation, access)
  }
  func advanceCursor(_ id: String?, action: SupportRealtimeAction, generation stamp: Int) {
    guard stamp == generation else { return }
    if action == .resync {
      eventCursor = nil
    } else if let id {
      eventCursor = id
    }
  }
  func recoverStream(_ access: String) async -> Bool {
    guard let current = session else { return false }
    guard current.accessToken == access else { return true }
    do {
      _ = try await refresh()
      return true
    } catch {
      return session != nil
    }
  }
}
