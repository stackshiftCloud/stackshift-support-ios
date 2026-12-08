import XCTest

@testable import StackshiftSupport

@MainActor final class SupportProfileTests: XCTestCase {
  func testVisitorsReadAndSetTheirOwnUnverifiedProfile() async throws {
    await MockURLProtocol.http.reset { request in
      XCTAssertEqual(request.url!.path, "/support/native/v1/profile")
      if request.httpMethod == "PUT" {
        return (
          200,
          json(
            #"{"display_name":"Amara","email":"amara@example.test","email_verified":false,"identified":false}"#
          )
        )
      }
      return (
        200, json(#"{"display_name":null,"email":null,"email_verified":false,"identified":false}"#)
      )
    }
    let client = testClient()
    await client.restore(SupportSession(accessToken: "access", refreshToken: "refresh"))
    let current = try await client.profile()
    XCTAssertFalse(current.identified)
    let saved = try await client.setProfile(displayName: " Amara ", email: " amara@example.test ")
    XCTAssertEqual(saved.displayName, "Amara")
    XCTAssertFalse(saved.emailVerified)
    let requests = await MockURLProtocol.http.all()
    let write = try XCTUnwrap(requests.last { $0.httpMethod == "PUT" })
    let body = try XCTUnwrap(
      JSONSerialization.jsonObject(with: requestBody(write)) as? [String: String])
    XCTAssertEqual(
      body,
      [
        "display_name": "Amara", "email": "amara@example.test",
        "timezone": TimeZone.current.identifier,
      ])
    do {
      _ = try await client.setProfile(displayName: " ")
      XCTFail("an empty profile was accepted")
    } catch SupportError.http(let status, _) {
      XCTAssertEqual(status, 422)
    }
  }

  func testSessionStartAndRefreshSendTheDeviceTimezone() async throws {
    await MockURLProtocol.http.reset { _ in
      (
        200,
        json(#"{"access_token":"access","refresh_token":"refresh"}"#)
      )
    }
    let client = testClient()
    _ = try await client.startAnonymous()
    _ = try await client.refresh()
    let requests = await MockURLProtocol.http.all()
    let start = try XCTUnwrap(requests.first { $0.url!.path == "/support/native/v1/sessions/anonymous" })
    let startBody = try XCTUnwrap(
      JSONSerialization.jsonObject(with: requestBody(start)) as? [String: String])
    XCTAssertEqual(startBody, ["publishable_key": "test-key", "timezone": TimeZone.current.identifier])
    let refresh = try XCTUnwrap(requests.first { $0.url!.path == "/support/native/v1/sessions/refresh" })
    let refreshBody = try XCTUnwrap(
      JSONSerialization.jsonObject(with: requestBody(refresh)) as? [String: String])
    XCTAssertEqual(refreshBody, ["refresh_token": "refresh", "timezone": TimeZone.current.identifier])
  }
}
