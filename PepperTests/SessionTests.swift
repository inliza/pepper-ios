import GoogleSignIn
import XCTest
@testable import Pepper

@MainActor private final class ProviderStub: LoginProvider {
    var configured = true
    var cached: String? = "Anterior"
    var result: String? = "Ana"
    func login() async throws -> String? { cached = result; return result }
    var failure: Error?
    func restore() async throws -> String? {
        if let failure { throw failure }
        return cached
    }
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

    @MainActor func testOfflineKeepsTheSessionUntilRetry() async throws {
        let marker = SessionMarker(url: URL.temporaryDirectory.appending(path: UUID().uuidString))
        defer { marker.clear() }
        try marker.save()
        let provider = ProviderStub()
        let session = SessionModel(provider: provider, marker: marker)
        for failure: Error in [URLError(.notConnectedToInternet), APIClient.APIError.invalidResponse] {
            provider.failure = failure
            if session.offline { await session.retry() } else { await session.start() }
            XCTAssertTrue(session.offline)
            XCTAssertFalse(session.busy)
            XCTAssertNil(session.name)
            XCTAssertNil(session.message)
            XCTAssertTrue(marker.exists)
            XCTAssertEqual(provider.cached, "Anterior")
        }
        provider.failure = nil
        await session.retry()
        XCTAssertEqual(session.name, "Anterior")
        XCTAssertFalse(session.offline)
    }

    @MainActor func testEndedSessionReturnsToLogin() async throws {
        let marker = SessionMarker(url: URL.temporaryDirectory.appending(path: UUID().uuidString))
        try marker.save()
        let provider = ProviderStub()
        provider.failure = APIClient.APIError.unauthorized
        let session = SessionModel(provider: provider, marker: marker)
        await session.start()
        XCTAssertFalse(session.offline)
        XCTAssertNil(session.name)
        XCTAssertNotNil(session.message)
        XCTAssertFalse(marker.exists)
        XCTAssertNil(provider.cached)
    }

    func testOnlyRejectedCredentialsEndTheSession() {
        func ended(_ domain: String, _ code: Int) -> Bool { GoogleLogin.ended(NSError(domain: domain, code: code)) }
        XCTAssertTrue(ended(kGIDSignInErrorDomain, GIDSignInError.refreshTokenExpired.rawValue))
        XCTAssertTrue(ended(kGIDSignInErrorDomain, GIDSignInError.hasNoAuthInKeychain.rawValue))
        XCTAssertTrue(ended("org.openid.appauth.oauth_token", -10))
        XCTAssertFalse(ended("org.openid.appauth.general", -5))
        XCTAssertFalse(ended(NSURLErrorDomain, NSURLErrorTimedOut))
        XCTAssertFalse(ended(kGIDSignInErrorDomain, GIDSignInError.unknown.rawValue))
    }

    func testProductionAddressInInfoPlist() throws {
        let value = Bundle.main.object(forInfoDictionaryKey: "PepperAPIURL") as? String
        let url = AppDependencies.productionURL(value)
        XCTAssertEqual(url.path(), "/api/v1")
        XCTAssertEqual(AppDependencies.apiURL(production: value).host(), "127.0.0.1")
    }
}
