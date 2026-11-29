import AuthenticationServices
import CryptoKit
import Foundation
import Security

struct DiscogsCredentials: Codable {
    let token: String
    let secret: String
}

struct DiscogsOAuth {
    let consumerKey: String
    let consumerSecret: String
    let callback = "vinilea1://discogs-callback"

    private func encode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")) ?? ""
    }

    func authorization(method: String, url: URL, token: DiscogsCredentials? = nil,
                       additional: [String: String] = [:],
                       nonce: String = UUID().uuidString.replacingOccurrences(of: "-", with: ""),
                       timestamp: String = String(Int(Date().timeIntervalSince1970))) -> String {
        var parameters = [
            "oauth_consumer_key": consumerKey,
            "oauth_nonce": nonce,
            "oauth_signature_method": "HMAC-SHA1",
            "oauth_timestamp": timestamp,
            "oauth_version": "1.0"
        ]
        if let token { parameters["oauth_token"] = token.token }
        parameters.merge(additional) { _, new in new }
        var signing = parameters.map { (encode($0.key), encode($0.value)) }
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        for item in components?.queryItems ?? [] {
            signing.append((encode(item.name), encode(item.value ?? "")))
        }
        signing.sort { $0.0 == $1.0 ? $0.1 < $1.1 : $0.0 < $1.0 }
        let parameterString = signing.map { "\($0.0)=\($0.1)" }.joined(separator: "&")
        var baseComponents = components!
        baseComponents.query = nil
        baseComponents.fragment = nil
        let base = [method.uppercased(), encode(baseComponents.url!.absoluteString), encode(parameterString)].joined(separator: "&")
        let key = SymmetricKey(data: Data("\(encode(consumerSecret))&\(encode(token?.secret ?? ""))".utf8))
        let signature = HMAC<Insecure.SHA1>.authenticationCode(for: Data(base.utf8), using: key)
        parameters["oauth_signature"] = Data(signature).base64EncodedString()
        return "OAuth " + parameters.sorted { $0.key < $1.key }
            .map { "\(encode($0.key))=\"\(encode($0.value))\"" }.joined(separator: ", ")
    }

    static let cancelledMessage = "Accesso annullato. Riprova con Discogs."

    static func isCancelled(_ error: Error) -> Bool {
        let nsError = error as NSError
        return nsError.domain == ASWebAuthenticationSessionErrorDomain &&
            nsError.code == ASWebAuthenticationSessionError.canceledLogin.rawValue
    }

    enum CallbackError: LocalizedError {
        case invalidCallback

        var errorDescription: String? {
            "La risposta di Discogs non corrisponde alla richiesta di accesso."
        }
    }

    func authorizationURL(for requestToken: DiscogsCredentials) -> URL {
        var components = URLComponents(string: "https://www.discogs.com/oauth/authorize")!
        components.queryItems = [URLQueryItem(name: "oauth_token", value: requestToken.token)]
        return components.url!
    }

    func verifier(from callbackURL: URL, requestToken: DiscogsCredentials) throws -> String {
        guard let expected = URLComponents(string: callback),
              let actual = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false),
              actual.scheme == expected.scheme,
              actual.host == expected.host,
              actual.path == expected.path else {
            throw CallbackError.invalidCallback
        }
        let tokenValues = actual.queryItems?.filter { $0.name == "oauth_token" } ?? []
        let verifierValues = actual.queryItems?.filter { $0.name == "oauth_verifier" } ?? []
        guard tokenValues.count == 1, tokenValues.first?.value == requestToken.token,
              verifierValues.count == 1, let verifier = verifierValues.first?.value,
              !verifier.isEmpty else {
            throw CallbackError.invalidCallback
        }
        return verifier
    }

    func requestToken() async throws -> DiscogsCredentials {
        try await exchange(url: URL(string: "https://api.discogs.com/oauth/request_token")!,
                           token: nil, additional: ["oauth_callback": callback], method: "GET")
    }

    func accessToken(requestToken: DiscogsCredentials, verifier: String) async throws -> DiscogsCredentials {
        try await exchange(url: URL(string: "https://api.discogs.com/oauth/access_token")!,
                           token: requestToken, additional: ["oauth_verifier": verifier], method: "POST")
    }

    private func exchange(url: URL, token: DiscogsCredentials?, additional: [String: String], method: String) async throws -> DiscogsCredentials {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("VinileA1/0.1", forHTTPHeaderField: "User-Agent")
        request.setValue(authorization(method: method, url: url, token: token, additional: additional), forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw DiscogsClient.Failure.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw DiscogsClient.Failure.http(status: http.statusCode, message: nil)
        }
        guard let text = String(data: data, encoding: .utf8),
              let items = URLComponents(string: "?" + text)?.queryItems,
              let value = items.first(where: { $0.name == "oauth_token" })?.value,
              let secret = items.first(where: { $0.name == "oauth_token_secret" })?.value else {
            throw DiscogsClient.Failure.invalidResponse
        }
        return DiscogsCredentials(token: value, secret: secret)
    }
}

final class DiscogsKeychain {
    private let service: String
    private let account: String
    private let deleteItem: (CFDictionary) -> OSStatus
    private let copyItem: (CFDictionary) -> (OSStatus, CFTypeRef?)

    init(service: String = "it.vinilea1.discogs", account: String = "session",
         deleteItem: @escaping (CFDictionary) -> OSStatus = SecItemDelete,
         copyItem: @escaping (CFDictionary) -> (OSStatus, CFTypeRef?) = { query in
             var result: CFTypeRef?
             let status = SecItemCopyMatching(query, &result)
             return (status, result)
         }) {
        self.service = service
        self.account = account
        self.deleteItem = deleteItem
        self.copyItem = copyItem
    }

    func load() throws -> DiscogsCredentials? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: account,
                                    kSecReturnData as String: true]
        let (status, result) = copyItem(query as CFDictionary)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
        guard let data = result as? Data else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(errSecDecode))
        }
        return try JSONDecoder().decode(DiscogsCredentials.self, from: data)
    }

    func save(_ credentials: DiscogsCredentials) throws {
        let data = try JSONEncoder().encode(credentials)
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: account]
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let added = SecItemAdd(item as CFDictionary, nil)
            guard added == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(added)) }
        } else if status != errSecSuccess {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }

    func remove() throws {
        let status = deleteItem([kSecClass as String: kSecClassGenericPassword,
                                 kSecAttrService as String: service,
                                 kSecAttrAccount as String: account] as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }
}
