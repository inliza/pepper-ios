import XCTest
@testable import Pepper

@MainActor private final class ProviderStub: LoginProvider {
    var configured = true
    var cached: String? = "Anterior"
    var result: String? = "Ana"
    func login() async throws -> String? { cached = result; return result }
    func restore() async throws -> String? { cached }
    func logout() { cached = nil }
}

final class SessionTests: XCTestCase {
    func testRefreshKeychain() throws {
        let store = RefreshStore(service: "pepper.tests." + UUID().uuidString)
        defer { store.clear() }
        XCTAssertNil(try store.load())
        try store.save("subject:first")
        XCTAssertEqual(try store.load(), "subject:first")
        try store.save("subject:second")
        XCTAssertEqual(try store.load(), "subject:second")
        store.clear()
        XCTAssertNil(try store.load())
    }

    @MainActor func testInstallRestoreLogoutAndReinstall() async throws {
        let marker = SessionMarker(url: URL.temporaryDirectory.appending(path: UUID().uuidString))
        defer { marker.clear() }
        let provider = ProviderStub()
        let first = SessionModel(provider: provider, marker: marker)
        await first.start()
        XCTAssertNil(first.name)
        XCTAssertNil(provider.cached)
        await first.login()
        XCTAssertEqual(first.name, "Ana")
        XCTAssertTrue(marker.exists)
        let reopened = SessionModel(provider: provider, marker: marker)
        await reopened.start()
        XCTAssertEqual(reopened.name, "Ana")
        reopened.logout()
        XCTAssertNil(reopened.name)
        XCTAssertNil(provider.cached)
        XCTAssertFalse(marker.exists)
        await first.login()
        marker.clear()
        let reinstalled = SessionModel(provider: provider, marker: marker)
        await reinstalled.start()
        XCTAssertNil(reinstalled.name)
        XCTAssertNil(provider.cached)
    }

    @MainActor func testCancellationAndMissingConfiguration() async {
        let provider = ProviderStub()
        let marker = SessionMarker(url: URL.temporaryDirectory.appending(path: UUID().uuidString))
        let session = SessionModel(provider: provider, marker: marker)
        await session.start()
        provider.result = nil
        await session.login()
        XCTAssertNil(session.name)
        XCTAssertFalse(marker.exists)
        provider.configured = false
        await session.login()
        XCTAssertNotNil(session.message)
        XCTAssertNil(session.name)
    }
}
