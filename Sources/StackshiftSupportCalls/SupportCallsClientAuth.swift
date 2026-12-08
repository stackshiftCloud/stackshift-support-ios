#if canImport(StackshiftSupport)
  import Foundation
  import StackshiftSupport

  public struct SupportCallsClientAuth: SupportCallsAuthorizing {
    public let apiOrigin: URL
    private let client: StackshiftSupportClient

    public init(client: StackshiftSupportClient, apiOrigin: URL) {
      self.client = client
      self.apiOrigin = apiOrigin
    }

    public func accessToken(forceRefresh: Bool) async throws -> String {
      if forceRefresh { return try await client.refresh().accessToken }
      guard let session = await client.currentSession() else {
        throw CallMediaError.http(401, "session_required")
      }
      return session.accessToken
    }
  }
#endif
