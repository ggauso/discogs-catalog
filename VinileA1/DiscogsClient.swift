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

    struct Profile: Decodable {
        let id: Int
        let username: String
        let avatar_url: String?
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
            var thumb: String? = nil
            var country: String? = nil
            var label: [String]? = nil
            var type: String? = nil
        }
        let pagination: Pagination?
        let results: [Result]
    }

    struct VersionsPage: Decodable {
        struct Version: Decodable, Identifiable {
            let id: Int
            let title: String?
            let format: String?
            let label: String?
            let catno: String?
            let country: String?
            let released: String?
            let thumb: String?
            var major_formats: [String]? = nil

            var displayFormat: String {
                let details = (format ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                var seen = Set<String>()
                return ((major_formats ?? []) + details).filter {
                    !$0.isEmpty && seen.insert($0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)).inserted
                }.joined(separator: ", ")
            }
        }
        let pagination: Pagination
        let versions: [Version]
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

    struct CollectionValue: Decodable {
        let minimum: String?
        let median: String?
        let maximum: String?

        var isEmpty: Bool { minimum == nil && median == nil && maximum == nil }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            func amount(_ key: CodingKeys) throws -> String? {
                let text = try values.decodeIfPresent(String.self, forKey: key)?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard let text, text.contains(where: \.isNumber) else { return nil }
                return text
            }
            minimum = try amount(.minimum)
            median = try amount(.median)
            maximum = try amount(.maximum)
        }

        private enum CodingKeys: String, CodingKey { case minimum, median, maximum }
    }

    struct MarketplacePrice: Decodable {
        let value: Decimal
        let currency: String

        var isUsable: Bool {
            value > 0 && Locale.Currency(currency).isISOCurrency
        }
    }

    struct MarketplaceStats: Decodable {
        let lowest_price: MarketplacePrice?
        let num_for_sale: Int?
        let blocked_from_sale: Bool?
    }

    struct AddedCopy: Decodable { let instance_id: Int }
    struct WriteResponse: Decodable {}

    struct Release: Decodable {
        struct Artist: Decodable { let name: String }
        struct Format: Decodable { let name: String; let descriptions: [String]? }
        struct Image: Decodable { let type: String?; let uri: String? }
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
        let title: String?
        let artists: [Artist]?
        let formats: [Format]?
        let images: [Image]?
        let master_id: Int?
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
            var master_id: Int? = nil
            var thumb: String? = nil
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

    func search(_ query: String, page: Int = 1) async throws -> SearchPage {
        try await get(path: ["database", "search"], query: [
            URLQueryItem(name: "q", value: query), URLQueryItem(name: "type", value: "release"),
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "per_page", value: "50")])
    }

    func versions(masterID: Int, page: Int) async throws -> VersionsPage {
        try await get(path: ["masters", String(masterID), "versions"], query: [
            URLQueryItem(name: "page", value: String(page)), URLQueryItem(name: "per_page", value: "50")])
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

    func profile(username: String) async throws -> Profile {
        try await get(path: ["users", username])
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

    func collectionValue(username: String) async throws -> CollectionValue {
        try await get(path: ["users", username, "collection", "value"], live: true)
    }

    func marketplaceStats(releaseID: Int) async throws -> MarketplaceStats {
        try await get(path: ["marketplace", "stats", String(releaseID)], live: true)
    }

    func priceSuggestions(releaseID: Int) async throws -> [String: MarketplacePrice?] {
        try await get(path: ["marketplace", "price_suggestions", String(releaseID)], live: true)
    }

    func copiesOfRelease(username: String, releaseID: Int, page: Int) async throws -> CollectionPage {
        try await get(path: ["users", username, "collection", "releases", String(releaseID)],
                      query: [URLQueryItem(name: "page", value: String(page)), URLQueryItem(name: "per_page", value: "100")])
    }

    func addCopy(username: String, folderID: Int, releaseID: Int) async throws -> AddedCopy {
        try await request(path: ["users", username, "collection", "folders", String(folderID), "releases", String(releaseID)], method: "POST")
    }

    func addWant(username: String, releaseID: Int) async throws -> WriteResponse {
        try await request(path: ["users", username, "wants", String(releaseID)], method: "PUT")
    }

    func removeCopy(username: String, folderID: Int, releaseID: Int, instanceID: Int) async throws {
        let _: WriteResponse = try await request(path: ["users", username, "collection", "folders", String(folderID), "releases", String(releaseID), "instances", String(instanceID)], method: "DELETE")
    }

    func removeWant(username: String, releaseID: Int) async throws {
        let _: WriteResponse = try await request(path: ["users", username, "wants", String(releaseID)], method: "DELETE")
    }

    private func get<Response: Decodable>(path: [String], query: [URLQueryItem] = [],
                                           live: Bool = false) async throws -> Response {
        try await request(path: path, query: query, method: "GET", live: live)
    }

    private func request<Response: Decodable>(path: [String], query: [URLQueryItem] = [],
                                               method: String, live: Bool = false) async throws -> Response {
        let url = path.reduce(baseURL) { $0.appendingPathComponent($1) }
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw Failure.invalidResponse
        }
        if !query.isEmpty { components.queryItems = query }
        guard let requestURL = components.url else { throw Failure.invalidResponse }
        var request = URLRequest(url: requestURL, cachePolicy: live ? .reloadIgnoringLocalCacheData : .useProtocolCachePolicy)
        request.httpMethod = method
        if live { request.setValue("no-store", forHTTPHeaderField: "Cache-Control") }
        request.setValue("VinileA1/0.1", forHTTPHeaderField: "User-Agent")
        request.setValue(authorization(request), forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.discogs.v2.discogs+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw Failure.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let message = try? JSONDecoder().decode(ErrorBody.self, from: data).message
            throw Failure.http(status: http.statusCode, message: message)
        }
        if data.isEmpty, Response.self == WriteResponse.self { return WriteResponse() as! Response }
        return try JSONDecoder().decode(Response.self, from: data)
    }
}

/// Keeps the pre-write snapshot when the outcome of a collection POST is unknown.
/// A pending snapshot belongs to one account and release and survives relaunches.
@MainActor
struct DiscogsCopyRecovery {
    enum Result {
        case added(Int, previousCount: Int)
        case found(Int)
        case uncertain
        case unavailable
        case revoked
    }

    let defaults: UserDefaults

    private func key(account: Int, releaseID: Int) -> String {
        "collection.pending.\(account).\(releaseID)"
    }

    func hasPending(account: Int, releaseID: Int) -> Bool {
        defaults.array(forKey: key(account: account, releaseID: releaseID)) != nil
    }

    private func copyIDs(client: DiscogsClient, username: String, releaseID: Int) async throws -> Set<Int> {
        var ids = Set<Int>()
        var page = 1
        repeat {
            let response = try await client.copiesOfRelease(username: username, releaseID: releaseID, page: page)
            ids.formUnion(response.releases.map(\.instance_id))
            page += 1
            if page > response.pagination.pages { break }
        } while true
        return ids
    }

    func add(client: DiscogsClient, username: String, account: Int, releaseID: Int,
             folderID: Int, maySubmit: () -> Bool) async -> Result {
        guard folderID != 0 else { return .unavailable }
        guard !hasPending(account: account, releaseID: releaseID) else { return .uncertain }
        let before: Set<Int>
        do { before = try await copyIDs(client: client, username: username, releaseID: releaseID) }
        catch let failure as DiscogsClient.Failure {
            if case .http(status: 401, message: _) = failure { return .revoked }
            return .unavailable
        } catch { return .unavailable }
        guard maySubmit() else { return .unavailable }
        let pending = key(account: account, releaseID: releaseID)
        defaults.set(Array(before), forKey: pending)
        do {
            let added = try await client.addCopy(username: username, folderID: folderID, releaseID: releaseID)
            defaults.set(added.instance_id, forKey: "collection.added.\(account).\(releaseID)")
            defaults.removeObject(forKey: pending)
            return .added(added.instance_id, previousCount: before.count)
        } catch let failure as DiscogsClient.Failure {
            if case .http(let status, _) = failure, (400..<500).contains(status), status != 408, status != 429 {
                defaults.removeObject(forKey: pending)
                if status == 401 { return .revoked }
                return .unavailable
            }
            return .uncertain
        } catch {
            return .uncertain
        }
    }

    func reconcile(client: DiscogsClient, username: String, account: Int, releaseID: Int) async -> Result {
        guard let before = defaults.array(forKey: key(account: account, releaseID: releaseID)) as? [Int] else { return .unavailable }
        do {
            let after = try await copyIDs(client: client, username: username, releaseID: releaseID)
            let added = after.subtracting(before)
            guard added.count == 1, let id = added.first else { return .uncertain }
            return .found(id)
        } catch let failure as DiscogsClient.Failure {
            if case .http(status: 401, message: _) = failure { return .revoked }
            return .uncertain
        } catch { return .uncertain }
    }

    func confirm(account: Int, releaseID: Int, instanceID: Int) {
        defaults.set(instanceID, forKey: "collection.added.\(account).\(releaseID)")
        clear(account: account, releaseID: releaseID)
    }

    func clear(account: Int, releaseID: Int) {
        defaults.removeObject(forKey: key(account: account, releaseID: releaseID))
    }
}
