import AppKit
import CryptoKit
import Foundation
import Network
import Security

let googleCalendarReadOnlyScope = "https://www.googleapis.com/auth/calendar.events.readonly"
let googleCalendarListReadOnlyScope = "https://www.googleapis.com/auth/calendar.calendarlist.readonly"
let googleCalendarAppCreatedScope = "https://www.googleapis.com/auth/calendar.app.created"
let googleCalendarReadOnlyScopes: Set<String> = [googleCalendarReadOnlyScope, googleCalendarListReadOnlyScope]
let googleCalendarRequiredScopes = googleCalendarReadOnlyScopes.union([googleCalendarAppCreatedScope])

enum GoogleCalendarOAuthError: LocalizedError {
    case invalidClientConfiguration
    case browserOpenFailed
    case listenerFailed
    case invalidCallback
    case accessDenied(String?)
    case cancelled
    case timedOut
    case tokenRequestFailed(String)
    case invalidTokenResponse
    case unexpectedScope
    case insufficientScopes
    case invalidGrant
    case corruptCredential
    case credentialEncodingFailed
    case keychainFailure(OSStatus)

    var requiresReconnect: Bool {
        switch self {
        case .invalidGrant, .insufficientScopes: return true
        default: return false
        }
    }

    var errorDescription: String? {
        switch self {
        case .invalidClientConfiguration: return "Import a valid Google OAuth desktop-app client credentials JSON file."
        case .browserOpenFailed: return "Could not open the browser for Google Calendar authorization."
        case .listenerFailed: return "Could not start the local Google Calendar sign-in callback."
        case .invalidCallback: return "Google returned an invalid sign-in callback. Please try connecting again."
        case .accessDenied: return "Google Calendar access was denied."
        case .cancelled: return "Google Calendar sign-in was cancelled."
        case .timedOut: return "Google Calendar sign-in timed out. Please try again."
        case .tokenRequestFailed(let message): return "Google token exchange failed: \(message)"
        case .invalidTokenResponse: return "Google returned an incomplete token response. Please reconnect Google Calendar."
        case .insufficientScopes: return "Google granted incomplete restricted-write calendar permissions. Reconnect to allow reading calendars and syncing MacJournal events."
        case .unexpectedScope: return "Google granted permissions beyond the requested restricted calendar access; access was rejected."
        case .invalidGrant: return "Google authorization expired or was revoked. Reconnect Google Calendar."
        case .corruptCredential: return "Saved Google Calendar credentials could not be read. Disconnect and reconnect."
        case .credentialEncodingFailed: return "Google Calendar credentials could not be saved securely."
        case .keychainFailure(let status): return "The macOS Keychain operation failed (\(status))."
        }
    }
}

@MainActor
final class GoogleCalendarOAuth {
    private let session: URLSession
    private let openURL: @MainActor (URL) -> Bool
    private var activeWaiter: OAuthCallbackWaiter?

    init(session: URLSession = .shared, openURL: @escaping @MainActor (URL) -> Bool = { NSWorkspace.shared.open($0) }) {
        self.session = session
        self.openURL = openURL
    }

    func authorize(client: GoogleOAuthClient) async throws -> GoogleOAuthTokens {
        let verifier = try Self.randomURLSafeString(byteCount: 32)
        let challenge = Self.pkceChallenge(for: verifier)
        let state = try Self.randomURLSafeString(byteCount: 32)
        let waiter = OAuthCallbackWaiter()
        activeWaiter = waiter
        let callback: URL
        do {
            callback = try await withTaskCancellationHandler {
                try await waiter.start(openURL: openURL, state: state, challenge: challenge, clientID: client.clientID)
            } onCancel: {
                waiter.finish(.failure(GoogleCalendarOAuthError.cancelled))
            }
        } catch {
            if activeWaiter === waiter { activeWaiter = nil }
            throw error
        }
        if activeWaiter === waiter { activeWaiter = nil }
        guard let components = URLComponents(url: callback, resolvingAgainstBaseURL: false) else {
            throw GoogleCalendarOAuthError.invalidCallback
        }
        guard Self.callbackIsValid(path: components.path, method: "GET",
                                   returnedState: components.queryItems?.first(where: { $0.name == "state" })?.value,
                                   expectedState: state),
              let items = components.queryItems else {
            throw GoogleCalendarOAuthError.invalidCallback
        }
        if let error = items.first(where: { $0.name == "error" })?.value {
            throw error == "access_denied" ? GoogleCalendarOAuthError.accessDenied(nil) : GoogleCalendarOAuthError.invalidCallback
        }
        guard let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty else {
            throw GoogleCalendarOAuthError.invalidCallback
        }
        var redirect = components
        redirect.query = nil
        redirect.fragment = nil
        guard let redirectURI = redirect.url?.absoluteString else { throw GoogleCalendarOAuthError.invalidCallback }
        return try await exchangeCode(code, verifier: verifier, client: client, redirectURI: redirectURI)
    }

    func refresh(tokens: GoogleOAuthTokens, client: GoogleOAuthClient) async throws -> GoogleOAuthTokens {
        var fields = ["client_id": client.clientID, "grant_type": "refresh_token", "refresh_token": tokens.refreshToken]
        if let secret = client.clientSecret { fields["client_secret"] = secret }
        let response = try await tokenRequest(fields)
        let grantedScopes: Set<String>
        if let scopeString = response["scope"] as? String {
            grantedScopes = try Self.validateScopes(scopeString)
        } else {
            grantedScopes = tokens.grantedScopes
        }
        guard let access = response["access_token"] as? String, !access.isEmpty,
              let expires = response["expires_in"] as? NSNumber, expires.doubleValue.isFinite, expires.doubleValue > 0 else { throw GoogleCalendarOAuthError.invalidTokenResponse }
        return GoogleOAuthTokens(accessToken: access,
                                 refreshToken: (response["refresh_token"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? tokens.refreshToken,
                                 expiresAt: Date().addingTimeInterval(expires.doubleValue),
                                 grantedScopes: grantedScopes)
    }

    func cancel() {
        activeWaiter?.finish(.failure(GoogleCalendarOAuthError.cancelled))
    }

    nonisolated static func pkceChallenge(for verifier: String) -> String {
        Data(SHA256.hash(data: Data(verifier.utf8))).base64URLString
    }

    nonisolated static func callbackIsValid(path: String, method: String, returnedState: String? = nil, expectedState: String? = nil) -> Bool {
        path == "/oauth2callback" && method == "GET" &&
            (expectedState == nil || returnedState == expectedState)
    }

    private func exchangeCode(_ code: String, verifier: String, client: GoogleOAuthClient, redirectURI: String) async throws -> GoogleOAuthTokens {
        var fields = ["client_id": client.clientID, "code": code, "code_verifier": verifier,
                      "grant_type": "authorization_code", "redirect_uri": redirectURI]
        if let secret = client.clientSecret { fields["client_secret"] = secret }
        let response = try await tokenRequest(fields)
        let grantedScopes = try Self.validateScopes(response["scope"] as? String)
        guard let access = response["access_token"] as? String, !access.isEmpty,
              let refresh = response["refresh_token"] as? String, !refresh.isEmpty,
              let expires = response["expires_in"] as? NSNumber, expires.doubleValue.isFinite, expires.doubleValue > 0 else { throw GoogleCalendarOAuthError.invalidTokenResponse }
        return GoogleOAuthTokens(accessToken: access, refreshToken: refresh,
                                 expiresAt: Date().addingTimeInterval(expires.doubleValue),
                                 grantedScopes: grantedScopes)
    }

    private func tokenRequest(_ fields: [String: String]) async throws -> [String: Any] {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(Self.formEncoded(fields).utf8)
        let data: Data
        let response: URLResponse
        do { (data, response) = try await session.data(for: request) }
        catch { throw GoogleCalendarOAuthError.tokenRequestFailed("network error") }
        guard let http = response as? HTTPURLResponse else { throw GoogleCalendarOAuthError.tokenRequestFailed("invalid response") }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GoogleCalendarOAuthError.tokenRequestFailed("Google returned invalid data")
        }
        guard (200..<300).contains(http.statusCode) else {
            if object["error"] as? String == "invalid_grant" { throw GoogleCalendarOAuthError.invalidGrant }
            let code = object["error"] as? String
            if code == "invalid_client" {
                throw GoogleCalendarOAuthError.tokenRequestFailed("OAuth client rejected. Import the Desktop app client JSON again.")
            }
            throw GoogleCalendarOAuthError.tokenRequestFailed("HTTP \(http.statusCode). Check the Google Cloud OAuth configuration.")
        }
        return object
    }

    nonisolated static func formEncoded(_ fields: [String: String]) -> String {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        return fields.keys.sorted().map { key in
            "\(key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key)=\(fields[key]!.addingPercentEncoding(withAllowedCharacters: allowed) ?? fields[key]!)"
        }.joined(separator: "&")
    }

    private static func validateScopes(_ scopeString: String?) throws -> Set<String> {
        guard let scopeString else {
            return googleCalendarRequiredScopes
        }
        let scopes = Set(scopeString.split(whereSeparator: \.isWhitespace).map(String.init))
        guard scopes.isSubset(of: googleCalendarRequiredScopes) else {
            throw GoogleCalendarOAuthError.unexpectedScope
        }
        guard googleCalendarRequiredScopes.isSubset(of: scopes) else {
            throw GoogleCalendarOAuthError.insufficientScopes
        }
        return scopes
    }

    private static func randomURLSafeString(byteCount: Int) throws -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            throw GoogleCalendarOAuthError.listenerFailed
        }
        return Data(bytes).base64URLString
    }
}

private extension Data {
    var base64URLString: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

private final class OAuthCallbackWaiter {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<URL, Error>?
    private var listener: NWListener?
    private var completed = false
    private var timeout: DispatchWorkItem?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private let queue = DispatchQueue(label: "com.nousresearch.macjournal.google-oauth")

    private var isActive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !completed
    }

    func start(openURL: @escaping @MainActor (URL) -> Bool, state: String, challenge: String, clientID: String) async throws -> URL {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
            lock.lock()
            if completed { lock.unlock(); continuation.resume(throwing: GoogleCalendarOAuthError.cancelled); return }
            self.continuation = continuation
            lock.unlock()
            do {
                let parameters = NWParameters.tcp
                parameters.includePeerToPeer = false
                parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(IPv4Address("127.0.0.1")!), port: .any)
                let listener = try NWListener(using: parameters, on: .any)
                let timeout = DispatchWorkItem { [weak self] in self?.finish(.failure(GoogleCalendarOAuthError.timedOut)) }
                lock.lock()
                guard !completed else { lock.unlock(); listener.cancel(); return }
                self.listener = listener
                self.timeout = timeout
                lock.unlock()
                listener.stateUpdateHandler = { [weak self, weak listener] stateValue in
                    guard let self, let listener else { return }
                    if case .ready = stateValue {
                        guard let port = listener.port,
                              let url = Self.authorizationURL(port: port, state: state, challenge: challenge, clientID: clientID) else {
                            self.finish(.failure(GoogleCalendarOAuthError.listenerFailed)); return
                        }
                        Task { @MainActor in
                            guard self.isActive else { return }
                            if !openURL(url) { self.finish(.failure(GoogleCalendarOAuthError.browserOpenFailed)) }
                        }
                    } else if case .failed = stateValue {
                        self.finish(.failure(GoogleCalendarOAuthError.listenerFailed))
                    }
                }
                listener.newConnectionHandler = { [weak self] connection in
                    guard let self else { connection.cancel(); return }
                    self.lock.lock()
                    guard !self.completed, self.connections.count < 8 else { self.lock.unlock(); connection.cancel(); return }
                    self.connections[ObjectIdentifier(connection)] = connection
                    self.lock.unlock()
                    connection.start(queue: self.queue)
                    self.receive(connection, data: Data())
                }
                queue.asyncAfter(deadline: .now() + 300, execute: timeout)
                listener.start(queue: queue)
            } catch { finish(.failure(GoogleCalendarOAuthError.listenerFailed)) }
        }
    }

    func finish(_ result: Result<URL, Error>) {
        lock.lock()
        guard !completed else { lock.unlock(); return }
        completed = true
        let continuation = self.continuation
        self.continuation = nil
        let listener = self.listener
        self.listener = nil
        let timeout = self.timeout
        self.timeout = nil
        let connections = Array(self.connections.values)
        self.connections.removeAll()
        lock.unlock()
        timeout?.cancel()
        listener?.cancel()
        for connection in connections { connection.cancel() }
        continuation?.resume(with: result)
    }

    private func receive(_ connection: NWConnection, data: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] chunk, _, complete, error in
            guard let self else { connection.cancel(); return }
            var bytes = data
            if let chunk { bytes.append(chunk) }
            if bytes.count > 16_384 {
                self.respond(connection, status: "431 Request Header Fields Too Large", result: .failure(GoogleCalendarOAuthError.invalidCallback))
                return
            }
            if let range = bytes.range(of: Data("\r\n\r\n".utf8)) {
                let header = String(decoding: bytes[..<range.lowerBound], as: UTF8.self)
                let parts = header.components(separatedBy: "\r\n").first?.split(separator: " ") ?? []
                self.lock.lock()
                let port = self.listener?.port
                self.lock.unlock()
                guard let port, parts.count == 3, parts[1].hasPrefix("/"),
                      let target = URL(string: "http://127.0.0.1:\(port.rawValue)\(parts[1])"),
                      GoogleCalendarOAuth.callbackIsValid(path: target.path, method: String(parts[0])) else {
                    self.respond(connection, status: "400 Bad Request", result: .failure(GoogleCalendarOAuthError.invalidCallback))
                    return
                }
                self.respond(connection, status: "200 OK", result: .success(target))
                return
            }
            if error != nil || complete {
                connection.cancel()
                self.finish(.failure(GoogleCalendarOAuthError.invalidCallback))
                return
            }
            self.receive(connection, data: bytes)
        }
    }

    private func respond(_ connection: NWConnection, status: String, result: Result<URL, Error>) {
        let body = status.hasPrefix("200") ? "Google sign-in response received. Return to MacJournal to check the connection." : "Invalid callback."
        let response = "HTTP/1.1 \(status)\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
        connection.send(content: Data(response.utf8), completion: .contentProcessed { [weak self] _ in
            self?.finish(result)
            connection.cancel()
        })
    }

    private static func authorizationURL(port: NWEndpoint.Port, state: String, challenge: String, clientID: String) -> URL? {
        var components = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")
        components?.queryItems = [URLQueryItem(name: "client_id", value: clientID),
                                  URLQueryItem(name: "redirect_uri", value: "http://127.0.0.1:\(port.rawValue)/oauth2callback"),
                                  URLQueryItem(name: "response_type", value: "code"),
                                  URLQueryItem(name: "scope", value: googleCalendarRequiredScopes.sorted().joined(separator: " ")),
                                  URLQueryItem(name: "access_type", value: "offline"),
                                  URLQueryItem(name: "prompt", value: "consent"),
                                  URLQueryItem(name: "state", value: state),
                                  URLQueryItem(name: "code_challenge", value: challenge),
                                  URLQueryItem(name: "code_challenge_method", value: "S256")]
        return components?.url
    }
}
