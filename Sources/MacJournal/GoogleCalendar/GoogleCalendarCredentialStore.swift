import Foundation
import Security

struct GoogleOAuthClient: Codable, Equatable {
    let clientID: String
    let clientSecret: String?

    init(clientID: String, clientSecret: String? = nil) {
        self.clientID = clientID
        self.clientSecret = clientSecret
    }

    static func fromDesktopJSON(_ data: Data) throws -> GoogleOAuthClient {
        let root: Any
        do {
            root = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw GoogleCalendarOAuthError.invalidClientConfiguration
        }
        guard let object = root as? [String: Any],
              let installed = object["installed"] as? [String: Any],
              object["web"] == nil,
              let clientID = installed["client_id"] as? String,
              !clientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let redirectURIs = installed["redirect_uris"] as? [String],
              !redirectURIs.isEmpty,
              redirectURIs.allSatisfy({ uri in
                  guard let parts = URLComponents(string: uri) else { return false }
                  return parts.scheme == "http" && (parts.host == "localhost" || parts.host == "127.0.0.1")
              }) else {
            throw GoogleCalendarOAuthError.invalidClientConfiguration
        }
        let secret = installed["client_secret"] as? String
        return GoogleOAuthClient(clientID: clientID, clientSecret: secret?.isEmpty == true ? nil : secret)
    }
}

struct GoogleOAuthTokens: Codable, Equatable {
    let accessToken: String
    let refreshToken: String
    let expiresAt: Date
    let grantedScopes: Set<String>

    var canReadAllCalendars: Bool {
        googleCalendarReadOnlyScopes.isSubset(of: grantedScopes)
    }

    var canSyncMacJournal: Bool {
        grantedScopes == googleCalendarRequiredScopes
    }

    init(accessToken: String, refreshToken: String, expiresAt: Date,
         grantedScopes: Set<String> = [googleCalendarReadOnlyScope]) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        self.grantedScopes = grantedScopes
    }

    private enum CodingKeys: String, CodingKey {
        case accessToken, refreshToken, expiresAt, grantedScopes
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        accessToken = try container.decode(String.self, forKey: .accessToken)
        refreshToken = try container.decode(String.self, forKey: .refreshToken)
        expiresAt = try container.decode(Date.self, forKey: .expiresAt)
        grantedScopes = try container.decodeIfPresent(Set<String>.self, forKey: .grantedScopes)
            ?? [googleCalendarReadOnlyScope]
    }
}

struct GoogleCalendarCredentials: Codable {
    var client: GoogleOAuthClient
    var tokens: GoogleOAuthTokens?

    init(client: GoogleOAuthClient, tokens: GoogleOAuthTokens? = nil) {
        self.client = client
        self.tokens = tokens
    }
}

struct GoogleCalendarCredentialStore {
    let service: String

    init(service: String = "com.nousresearch.macjournal.google-calendar") {
        self.service = service
    }

    func load() throws -> GoogleCalendarCredentials? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            throw keychainError(status)
        }
        do {
            return try JSONDecoder().decode(GoogleCalendarCredentials.self, from: data)
        } catch {
            throw GoogleCalendarOAuthError.corruptCredential
        }
    }

    func save(_ credentials: GoogleCalendarCredentials) throws {
        let data: Data
        do {
            data = try JSONEncoder().encode(credentials)
        } catch {
            throw GoogleCalendarOAuthError.credentialEncodingFailed
        }
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let status = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var query = baseQuery
            attributes.forEach { query[$0.key] = $0.value }
            let addStatus = SecItemAdd(query as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw keychainError(addStatus) }
        } else if status != errSecSuccess {
            throw keychainError(status)
        }
    }

    func delete() throws {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw keychainError(status)
        }
    }

    private var baseQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: "default"]
    }

    private func keychainError(_ status: OSStatus) -> Error {
        GoogleCalendarOAuthError.keychainFailure(status)
    }
}
