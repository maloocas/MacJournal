import Foundation
import XCTest
@testable import MacJournal

final class GoogleCalendarOAuthTests: XCTestCase {
    func testPKCEChallengeKnownVector() {
        XCTAssertEqual(GoogleCalendarOAuth.pkceChallenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"),
                       "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    func testCallbackRequiresExpectedPathMethodAndState() {
        XCTAssertTrue(GoogleCalendarOAuth.callbackIsValid(path: "/oauth2callback", method: "GET",
                                                          returnedState: "secret-state", expectedState: "secret-state"))
        XCTAssertFalse(GoogleCalendarOAuth.callbackIsValid(path: "/oauth2callback", method: "GET",
                                                           returnedState: "wrong", expectedState: "secret-state"))
        XCTAssertFalse(GoogleCalendarOAuth.callbackIsValid(path: "/other", method: "GET",
                                                           returnedState: "secret-state", expectedState: "secret-state"))
        XCTAssertFalse(GoogleCalendarOAuth.callbackIsValid(path: "/oauth2callback", method: "POST",
                                                           returnedState: "secret-state", expectedState: "secret-state"))
    }

    func testDesktopCredentialsAcceptedAndWebCredentialsRejected() throws {
        let desktop = Data(#"{"installed":{"client_id":"desktop-id","client_secret":"secret","redirect_uris":["http://localhost"]}}"#.utf8)
        XCTAssertEqual(try GoogleOAuthClient.fromDesktopJSON(desktop), GoogleOAuthClient(clientID: "desktop-id", clientSecret: "secret"))
        let web = Data(#"{"web":{"client_id":"web-id","client_secret":"secret","redirect_uris":["https://example.com"]}}"#.utf8)
        XCTAssertThrowsError(try GoogleOAuthClient.fromDesktopJSON(web))
    }

    func testFormEncodingEscapesReservedCharacters() {
        XCTAssertEqual(GoogleCalendarOAuth.formEncoded(["client id": "a+b&c", "scope": googleCalendarReadOnlyScope]),
                       "client%20id=a%2Bb%26c&scope=https%3A%2F%2Fwww.googleapis.com%2Fauth%2Fcalendar.events.readonly")
    }
    @MainActor
    func testRealLoopbackAuthorizationExchangesMatchingRedirectAndPKCE() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [OAuthTokenURLProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel(); OAuthTokenURLProtocol.handler = nil }
        let probe = OAuthAuthorizationProbe()
        OAuthTokenURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.absoluteString, "https://oauth2.googleapis.com/token")
            XCTAssertEqual(request.httpMethod, "POST")
            let fields = OAuthTokenURLProtocol.fields(request)
            let authorization = URLComponents(url: try XCTUnwrap(probe.url), resolvingAgainstBaseURL: false)!
            let authorizationFields = Dictionary(uniqueKeysWithValues: authorization.queryItems!.map { ($0.name, $0.value ?? "") })
            XCTAssertEqual(fields["redirect_uri"], authorizationFields["redirect_uri"])
            XCTAssertEqual(fields["code"], "test-code+reserved")
            XCTAssertEqual(GoogleCalendarOAuth.pkceChallenge(for: try XCTUnwrap(fields["code_verifier"])), authorizationFields["code_challenge"])
            XCTAssertEqual(Set(authorizationFields["scope", default: ""].split(separator: " ").map(String.init)), googleCalendarRequiredScopes)
            XCTAssertEqual(googleCalendarAppCreatedScope, "https://www.googleapis.com/auth/calendar.app.created")
            let scope = googleCalendarRequiredScopes.sorted().joined(separator: " ")
            return (200, #"{"access_token":"access","refresh_token":"persistent","expires_in":3600,"scope":"\#(scope)"}"#)
        }
        let oauth = GoogleCalendarOAuth(session: session, openURL: { url in
            probe.url = url
            let fields = Dictionary(uniqueKeysWithValues: URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!.map { ($0.name, $0.value ?? "") })
            var callback = URLComponents(string: fields["redirect_uri"]!)!
            XCTAssertEqual(callback.host, "127.0.0.1")
            XCTAssertNotNil(callback.port)
            callback.queryItems = [URLQueryItem(name: "state", value: fields["state"]), URLQueryItem(name: "code", value: "test-code+reserved")]
            Task {
                do { _ = try await URLSession.shared.data(from: callback.url!) }
                catch { XCTFail("Loopback callback failed: \(error)") }
            }
            return true
        })
        let authorization = Task { try await oauth.authorize(client: GoogleOAuthClient(clientID: "desktop", clientSecret: "secret")) }
        let deadline = Task {
            try await Task.sleep(nanoseconds: 5_000_000_000)
            authorization.cancel()
        }
        defer { deadline.cancel() }
        let tokens = try await authorization.value
        XCTAssertEqual(tokens.refreshToken, "persistent")
        XCTAssertEqual(tokens.grantedScopes, googleCalendarRequiredScopes)
        XCTAssertTrue(tokens.canSyncMacJournal)
        XCTAssertTrue(tokens.canReadAllCalendars)
    }

    @MainActor
    func testSilentRefreshPreservesPermissionsAndRefreshTokenWhenScopeOmitted() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [OAuthTokenURLProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel(); OAuthTokenURLProtocol.handler = nil }
        let oauth = GoogleCalendarOAuth(session: session, openURL: { _ in
            XCTFail("Silent refresh must not open a sign-in browser")
            return false
        })
        OAuthTokenURLProtocol.handler = { request in
            let fields = OAuthTokenURLProtocol.fields(request)
            XCTAssertEqual(fields["grant_type"], "refresh_token")
            XCTAssertEqual(fields["refresh_token"], "keep-this-refresh-token")
            return (200, #"{"access_token":"fresh","expires_in":3600}"#)
        }
        let old = GoogleOAuthTokens(accessToken: "old", refreshToken: "keep-this-refresh-token",
                                    expiresAt: .distantPast, grantedScopes: googleCalendarReadOnlyScopes)
        let refreshed = try await oauth.refresh(tokens: old, client: GoogleOAuthClient(clientID: "desktop"))
        XCTAssertEqual(refreshed.accessToken, "fresh")
        XCTAssertEqual(refreshed.refreshToken, old.refreshToken)
        XCTAssertEqual(refreshed.grantedScopes, googleCalendarReadOnlyScopes)
        XCTAssertTrue(refreshed.canReadAllCalendars)

        OAuthTokenURLProtocol.handler = { _ in
            (200, #"{"access_token":"partial","expires_in":3600,"scope":"https://www.googleapis.com/auth/calendar.events.readonly"}"#)
        }
        do {
            _ = try await oauth.refresh(tokens: old, client: GoogleOAuthClient(clientID: "desktop"))
            XCTFail("A partial read-only grant should require an explicit reconnect")
        } catch let error as GoogleCalendarOAuthError {
            if case .insufficientScopes = error {} else { XCTFail("Expected insufficientScopes, got \(error)") }
            XCTAssertTrue(error.requiresReconnect)
        }

        OAuthTokenURLProtocol.handler = { _ in
            (200, #"{"access_token":"too-broad","expires_in":3600,"scope":"https://www.googleapis.com/auth/calendar.events"}"#)
        }
        do {
            _ = try await oauth.refresh(tokens: old, client: GoogleOAuthClient(clientID: "desktop"))
            XCTFail("A grant with write permissions must be rejected")
        } catch GoogleCalendarOAuthError.unexpectedScope {}
    }

    func testLegacyAndCurrentTokenCodableScopes() throws {
        let legacyJSON = #"{"accessToken":"old","refreshToken":"persistent","expiresAt":0}"#.data(using: .utf8)!
        let legacy = try JSONDecoder().decode(GoogleOAuthTokens.self, from: legacyJSON)
        XCTAssertEqual(legacy.grantedScopes, [googleCalendarReadOnlyScope])
        XCTAssertFalse(legacy.canReadAllCalendars)
        XCTAssertFalse(legacy.canSyncMacJournal)

        let current = GoogleOAuthTokens(accessToken: "new", refreshToken: "persistent",
                                        expiresAt: Date(timeIntervalSince1970: 42),
                                        grantedScopes: googleCalendarRequiredScopes)
        let roundTripped = try JSONDecoder().decode(GoogleOAuthTokens.self,
                                                    from: JSONEncoder().encode(current))
        XCTAssertEqual(roundTripped, current)
        XCTAssertTrue(roundTripped.canReadAllCalendars)
        XCTAssertTrue(roundTripped.canSyncMacJournal)
        let broader = GoogleOAuthTokens(accessToken: "extra", refreshToken: "persistent",
                                        expiresAt: .distantFuture,
                                        grantedScopes: googleCalendarRequiredScopes.union(["https://www.googleapis.com/auth/calendar.events"]))
        XCTAssertFalse(broader.canSyncMacJournal)
    }

    @MainActor
    func testRevokedRefreshGrantRequiresExplicitReconnect() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [OAuthTokenURLProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel(); OAuthTokenURLProtocol.handler = nil }
        OAuthTokenURLProtocol.handler = { _ in (400, #"{"error":"invalid_grant"}"#) }
        let oauth = GoogleCalendarOAuth(session: session, openURL: { _ in XCTFail("Must not sign in automatically"); return false })
        do {
            _ = try await oauth.refresh(tokens: GoogleOAuthTokens(accessToken: "old", refreshToken: "revoked", expiresAt: .distantPast), client: GoogleOAuthClient(clientID: "desktop"))
            XCTFail("Revoked authorization should require reconnection")
        } catch let error as GoogleCalendarOAuthError {
            XCTAssertTrue(error.requiresReconnect)
        }
    }
}

private final class OAuthAuthorizationProbe {
    private let lock = NSLock()
    private var storedURL: URL?
    var url: URL? {
        get { lock.lock(); defer { lock.unlock() }; return storedURL }
        set { lock.lock(); storedURL = newValue; lock.unlock() }
    }
}

private final class OAuthTokenURLProtocol: URLProtocol {
    static var handler: ((URLRequest) throws -> (Int, String))?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            let (status, body) = try Self.handler!(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}

    static func fields(_ request: URLRequest) -> [String: String] {
        var data = request.httpBody ?? Data()
        if data.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                data.append(contentsOf: buffer.prefix(count))
            }
        }
        let query = String(decoding: data, as: UTF8.self)
        return Dictionary(uniqueKeysWithValues: (URLComponents(string: "https://example.invalid/?\(query)")?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
    }
}
