import CryptoKit
import Foundation
import Security

struct SpotifyCatalog {
    static var clientID: String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "SpotifyClientID") as? String else { return nil }
        let id = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return isIdentifier(id) ? id : nil
    }

    static func webSearch(title: String, artist: String) -> URL {
        let query = "\(title) \(artist)".trimmingCharacters(in: .whitespacesAndNewlines)
        var target = URLComponents(string: "https://open.spotify.com/search")!
        target.percentEncodedPath += "/" + escape(query)
        return target.url!
    }

    enum Failure: Error {
        case invalidResponse
        case accessDenied
        case rateLimited
        case unauthorized
    }

    struct Login {
        static let callbackScheme = "it.vinilea1.spotify"
        private static let callback = URL(string: "\(callbackScheme)://callback/spotify")!

        let clientID: String
        private let state: String
        private let verifier: String

        init(clientID: String) throws {
            self.clientID = clientID
            state = try Self.randomValue()
            verifier = try Self.randomValue()
        }

        var authorizationURL: URL {
            let challenge = Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
            return SpotifyCatalog.url("https://accounts.spotify.com/authorize", query: [
                ("client_id", clientID), ("response_type", "code"),
                ("redirect_uri", Self.callback.absoluteString), ("state", state),
                ("code_challenge_method", "S256"), ("code_challenge", challenge)
            ])
        }

        func tokenRequest(callback: URL) throws -> URLRequest {
            guard callback.scheme == Self.callback.scheme, callback.host == Self.callback.host,
                  callback.path == Self.callback.path, callback.user == nil, callback.password == nil,
                  callback.port == nil, callback.fragment == nil,
                  let query = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems,
                  query.filter({ $0.name == "state" }).map(\.value) == [state] else {
                throw Failure.invalidResponse
            }
            if let error = query.first(where: { $0.name == "error" }) {
                if error.value == "access_denied" { throw CancellationError() }
                throw Failure.invalidResponse
            }
            let codes = query.filter { $0.name == "code" }
            guard codes.count == 1, let code = codes.first?.value, !code.isEmpty else {
                throw Failure.invalidResponse
            }

            var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(SpotifyCatalog.encoded([
                ("grant_type", "authorization_code"), ("code", code),
                ("redirect_uri", Self.callback.absoluteString), ("client_id", clientID), ("code_verifier", verifier)
            ]).utf8)
            return request
        }

        private static func randomValue() throws -> String {
            var entropy = [UInt8](repeating: 0, count: 32)
            guard SecRandomCopyBytes(kSecRandomDefault, entropy.count, &entropy) == errSecSuccess else {
                throw Failure.invalidResponse
            }
            return base64URL(Data(entropy))
        }

        private static func base64URL(_ data: Data) -> String {
            data.base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
        }
    }

    struct Token {
        fileprivate let value: String
        fileprivate let expiresAt: Date
        var isValid: Bool { expiresAt.timeIntervalSinceNow > 30 }
    }

    struct Album: Decodable, Identifiable {
        struct Artist: Decodable { let name: String }

        let id: String
        let name: String
        let artists: [Artist]
        let release_date: String?
        let total_tracks: Int

        var artist: String { artists.map(\.name).joined(separator: ", ") }
        var year: String? { release_date.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil } }
        var url: URL { URL(string: "https://open.spotify.com/album/\(id)")! }
    }

    struct Track: Decodable {
        let name: String
        let explicit: Bool
        let duration_ms: Int?
    }

    private struct TokenResponse: Decodable {
        let access_token: String
        let expires_in: TimeInterval
        let token_type: String
    }

    private struct Page<Item: Decodable>: Decodable {
        let items: [Item]
        let next: String?
    }

    private struct SearchResponse: Decodable {
        let albums: Page<Album>
    }

    private static let session = URLSession(configuration: .ephemeral,
                                            delegate: NoRedirect(), delegateQueue: nil)
    private let session: URLSession

    init(session: URLSession? = nil) {
        self.session = session ?? Self.session
    }

    func token(for login: Login, callback: URL) async throws -> Token {
        let response: TokenResponse = try await decode(login.tokenRequest(callback: callback))
        guard response.token_type.caseInsensitiveCompare("Bearer") == .orderedSame,
              !response.access_token.isEmpty, response.expires_in > 0 else { throw Failure.invalidResponse }
        return Token(value: response.access_token, expiresAt: Date().addingTimeInterval(response.expires_in))
    }

    func albums(title: String, artist: String, token: Token) async throws -> [Album] {
        let album = title.replacingOccurrences(of: "\"", with: " ")
        let performer = artist.replacingOccurrences(of: "\"", with: " ")
        let query = performer.isEmpty ? "album:\"\(album)\"" : "album:\"\(album)\" artist:\"\(performer)\""
        let response: SearchResponse = try await decode(request("/search", query: [
            ("q", query), ("type", "album"), ("limit", "10")
        ], token: token))
        var seen = Set<String>()
        return response.albums.items.filter { Self.isIdentifier($0.id) && seen.insert($0.id).inserted }
    }

    func tracks(album: Album, token: Token) async throws -> [Track] {
        guard Self.isIdentifier(album.id) else { throw Failure.invalidResponse }
        var tracks = [Track]()
        repeat {
            let page: Page<Track> = try await decode(request("/albums/\(album.id)/tracks", query: [
                ("limit", "50"), ("offset", String(tracks.count))
            ], token: token))
            tracks.append(contentsOf: page.items)
            if page.next == nil { return tracks }
            guard !page.items.isEmpty, tracks.count < max(100, album.total_tracks) else {
                throw Failure.invalidResponse
            }
        } while !Task.isCancelled
        throw CancellationError()
    }

    private func request(_ path: String, query: [(String, String)], token: Token) throws -> URLRequest {
        guard token.isValid else { throw Failure.unauthorized }
        var request = URLRequest(url: Self.url("https://api.spotify.com/v1\(path)", query: query))
        request.setValue("Bearer \(token.value)", forHTTPHeaderField: "Authorization")
        return request
    }

    private func decode<T: Decodable>(_ request: URLRequest) async throws -> T {
        let (data, response) = try await session.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: return try JSONDecoder().decode(T.self, from: data)
        case 401: throw Failure.unauthorized
        case 403: throw Failure.accessDenied
        case 429: throw Failure.rateLimited
        default: throw Failure.invalidResponse
        }
    }

    private static func isIdentifier(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) }
    }

    private static func url(_ base: String, query: [(String, String)]) -> URL {
        var components = URLComponents(string: base)!
        components.percentEncodedQuery = encoded(query)
        return components.url!
    }

    private static func encoded(_ pairs: [(String, String)]) -> String {
        pairs.map { key, value in "\(key)=\(escape(value))" }.joined(separator: "&")
    }

    private static func escape(_ value: String) -> String {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
}
