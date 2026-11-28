import Foundation

/// The network boundary for Discogs. Credentials are supplied by the session,
/// never embedded in URLs or written to the project.
struct DiscogsClient {
    enum Failure: LocalizedError {
        case invalidResponse
        case http(status: Int, message: String?)

        var errorDescription: String? {
            switch self {
            case .invalidResponse:
                return "Risposta Discogs non valida."
            case let .http(status, message):
                _ = message
                _ = status
                return "Discogs ha risposto con un errore. Riprova."
            }
        }
    }

    private struct ErrorBody: Decodable { let message: String? }

    struct Identity: Decodable {
        let id: Int
        let username: String
    }

    struct Pagination: Decodable {
        let page: Int
        let pages: Int
        let items: Int
    }

    struct SearchPage: Decodable {
        struct Result: Decodable, Identifiable {
            let id: Int
            let title: String
            let master_id: Int?
            let year: String?
            let format: [String]?
            let catno: String?
            let cover_image: String?
        }
        let results: [Result]
    }

    struct WantsPage: Decodable {
        struct Want: Decodable, Identifiable {
            let id: Int
            let basic_information: CollectionItem.Information
        }
        let pagination: Pagination
        let wants: [Want]
    }

    struct CollectionPage: Decodable {
        let pagination: Pagination
        let releases: [CollectionItem]
    }

    struct Release: Decodable {
        struct Label: Decodable {
            let name: String
            let catno: String?
        }

        struct Track: Decodable {
            let position: String?
            let title: String
            let duration: String?
            let type_: String?
        }

        let id: Int
        let year: Int?
        let country: String?
        let labels: [Label]?
        let tracklist: [Track]?
    }

    struct CollectionFolders: Decodable {
        struct Folder: Decodable {
            let id: Int
            let name: String
        }
        let folders: [Folder]
    }

    struct CollectionFields: Decodable {
        struct Field: Decodable {
            let id: Int
            let name: String
        }
        let fields: [Field]
    }

    struct CollectionItem: Decodable {
        struct Information: Decodable {
            struct Artist: Decodable { let name: String }
            struct Label: Decodable { let catno: String?; let name: String? }
            struct Format: Decodable { let name: String }

            let title: String
            let year: Int?
            let artists: [Artist]?
            let labels: [Label]?
            let formats: [Format]?
            let cover_image: String?
        }

        struct Note: Decodable {
            let field_id: Int
            let value: String

            enum CodingKeys: String, CodingKey { case field_id, value }

            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                field_id = try container.decode(Int.self, forKey: .field_id)
                if let text = try? container.decode(String.self, forKey: .value) {
                    value = text
                } else if let number = try? container.decode(Int.self, forKey: .value) {
                    value = String(number)
                } else {
                    value = ""
                }
            }
        }

        let id: Int
        let instance_id: Int
        let folder_id: Int?
        let date_added: String?
        let notes: [Note]?
        let basic_information: Information
    }

    private let session: URLSession
    private let authorization: (URLRequest) -> String
    private let baseURL: URL

    init(authorization: String, session: URLSession = .shared,
         baseURL: URL = URL(string: "https://api.discogs.com")!) {
        self.authorization = { _ in authorization }
        self.session = session
        self.baseURL = baseURL
    }

    init(oauth: DiscogsOAuth, credentials: DiscogsCredentials,
         session: URLSession = .shared,
         baseURL: URL = URL(string: "https://api.discogs.com")!) {
        self.authorization = { request in
            oauth.authorization(method: request.httpMethod ?? "GET", url: request.url!, token: credentials)
        }
        self.session = session
        self.baseURL = baseURL
    }

    func search(_ query: String) async throws -> SearchPage {
        try await get(path: ["database", "search"], query: [
            URLQueryItem(name: "q", value: query), URLQueryItem(name: "type", value: "release"),
            URLQueryItem(name: "per_page", value: "50")])
    }

    func featuredReleases(query: String, page: Int) async throws -> [SearchPage.Result] {
        let response: SearchPage = try await get(path: ["database", "search"], query: [
            URLQueryItem(name: "q", value: query), URLQueryItem(name: "type", value: "release"),
            URLQueryItem(name: "format", value: "Vinyl"), URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "per_page", value: "50")])
        return response.results
    }

    func wants(username: String, page: Int) async throws -> WantsPage {
        try await get(path: ["users", username, "wants"], query: [
            URLQueryItem(name: "page", value: String(page)), URLQueryItem(name: "per_page", value: "100")])
    }

    func identity() async throws -> Identity {
        try await get(path: ["oauth", "identity"])
    }

    func release(id: Int) async throws -> Release {
        try await get(path: ["releases", String(id)])
    }

    func collectionFolders(username: String) async throws -> CollectionFolders {
        try await get(path: ["users", username, "collection", "folders"])
    }

    func collectionFields(username: String) async throws -> CollectionFields {
        try await get(path: ["users", username, "collection", "fields"])
    }

    func collectionPage(username: String, page: Int) async throws -> CollectionPage {
        try await get(path: ["users", username, "collection", "folders", "0", "releases"],
                      query: [URLQueryItem(name: "page", value: String(page)),
                              URLQueryItem(name: "per_page", value: "100")])
    }

    private func get<Response: Decodable>(path: [String], query: [URLQueryItem] = []) async throws -> Response {
        let url = path.reduce(baseURL) { $0.appendingPathComponent($1) }
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw Failure.invalidResponse
        }
        if !query.isEmpty { components.queryItems = query }
        guard let requestURL = components.url else { throw Failure.invalidResponse }
        var request = URLRequest(url: requestURL)
        request.setValue("VinileA1/0.1", forHTTPHeaderField: "User-Agent")
        request.setValue(authorization(request), forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.discogs.v2.discogs+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw Failure.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let message = try? JSONDecoder().decode(ErrorBody.self, from: data).message
            throw Failure.http(status: http.statusCode, message: message)
        }
        return try JSONDecoder().decode(Response.self, from: data)
    }
}
