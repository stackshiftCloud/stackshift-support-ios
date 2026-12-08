import Foundation
import XCTest

@testable import StackshiftSupport

final class FakeEventServer: @unchecked Sendable {
  private let lock = NSLock()
  private var statuses: [Int]
  private var requests: [URLRequest] = []
  private var streams: [AsyncThrowingStream<Data, Error>.Continuation] = []
  init(statuses: [Int] = []) { self.statuses = statuses }
  var connector: SupportEventConnector { { request in self.connect(request) } }
  private func connect(_ request: URLRequest) -> SupportEventConnection {
    lock.withLock {
      requests.append(request)
      let status = statuses.isEmpty ? 200 : statuses.removeFirst()
      let (stream, continuation) = AsyncThrowingStream<Data, Error>.makeStream()
      if status == 200 { streams.append(continuation) } else { continuation.finish() }
      return SupportEventConnection(status: status, chunks: stream)
    }
  }
  func send(_ text: String) { lock.withLock { streams.last?.yield(Data(text.utf8)) } }
  func close() { lock.withLock { streams.last?.finish() } }
  var connections: [URLRequest] { lock.withLock { requests } }
}

func messageEvent(_ cursor: String, conversation: String = conversationID, type: String = "message.created")
  -> String
{
  "id: \(cursor)\nevent: \(type)\ndata: {\"id\":\"e-\(cursor)\",\"publication_sequence\":1,\"event_type\":\"\(type)\",\"audience\":\"customer\",\"resource_type\":\"message\",\"resource_id\":\"m-\(cursor)\",\"payload\":{\"conversation_id\":\"\(conversation)\"},\"occurred_at\":\"2026-10-12T00:00:00Z\"}\n\n"
}

func caseEvent(_ cursor: String, conversation: String = conversationID) -> String {
  "id: \(cursor)\nevent: case.updated\ndata: {\"id\":\"e-\(cursor)\",\"publication_sequence\":2,\"event_type\":\"case.updated\",\"audience\":\"customer\",\"resource_type\":\"case\",\"resource_id\":\"case-\(cursor)\",\"payload\":{\"conversation_id\":\"\(conversation)\"},\"occurred_at\":\"2026-10-12T00:00:00Z\"}\n\n"
}

@MainActor func eventually(
  timeout: Duration = .seconds(3), _ condition: @MainActor () async -> Bool
) async throws {
  let deadline = ContinuousClock.now + timeout
  while ContinuousClock.now < deadline {
    if await condition() { return }
    try await Task.sleep(for: .milliseconds(10))
  }
  XCTFail("Condition not met before timeout")
}
