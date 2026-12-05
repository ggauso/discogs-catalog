import AuthenticationServices
import OSLog
import Security
import SwiftUI

@MainActor
final class DiscogsSession: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    @Published private(set) var identity: DiscogsClient.Identity?
    @Published private(set) var profile: DiscogsClient.Profile?
    @Published private(set) var copies: [DiscogsClient.CollectionItem] = []
    @Published private(set) var loading = false
    @Published private(set) var restoring = true
    @Published private(set) var retryingRestoration = false
    @Published private(set) var progress: (Int, Int)?
    @Published private(set) var incomplete = false
    @Published private(set) var wantedIDs: Set<Int>?
    @Published private(set) var wantsChange = 0
    @Published private(set) var wantedMasters: [Int: Int] = [:]
    @Published private(set) var savingRelease = false
    @Published var error: String?
    @Published var signOutFailure = false
    #if DEBUG
    @Published private var testPendingRevision = 0
    private var testSecondAccount = false
    @Published private(set) var testLateProfileArrived = false
    #endif

    private let keychain: DiscogsKeychain = {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-test-removals") {
            if ProcessInfo.processInfo.arguments.contains("--ui-test-keychain-corrupt") {
                return DiscogsKeychain(service: "it.vinilea1.discogs.fixture", copyItem: { _ in (errSecSuccess, Data("invalid".utf8) as CFData) })
            }
            if ProcessInfo.processInfo.arguments.contains("--ui-test-keychain-read-fails") {
                return DiscogsKeychain(service: "it.vinilea1.discogs.fixture", copyItem: { _ in (errSecInteractionNotAllowed, nil) })
            }
            if ProcessInfo.processInfo.arguments.contains("--ui-test-keychain-remove-fails") {
                return DiscogsKeychain(service: "it.vinilea1.discogs.fixture", deleteItem: { _ in errSecInteractionNotAllowed })
            }
            return DiscogsKeychain(service: "it.vinilea1.discogs.fixture")
        }
        #endif
        return DiscogsKeychain()
    }()
    private let loginLog = Logger(subsystem: "it.vinilea1.banco", category: "DiscogsLogin")
    private var webSession: ASWebAuthenticationSession?
    private var generation = 0
    private var wantsRevision = 0
    private var credentials: DiscogsCredentials?
    private var nextPage = 1

    private var oauth: DiscogsOAuth? {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-test-removals") {
            return DiscogsOAuth(consumerKey: "fixture", consumerSecret: "fixture")
        }
        #endif
        guard let key = Bundle.main.object(forInfoDictionaryKey: "DiscogsConsumerKey") as? String,
              let secret = Bundle.main.object(forInfoDictionaryKey: "DiscogsConsumerSecret") as? String,
              !key.isEmpty, !secret.isEmpty, !key.contains("$("), !secret.contains("$(") else { return nil }
        return DiscogsOAuth(consumerKey: key, consumerSecret: secret)
    }

    private func client(oauth: DiscogsOAuth, credentials: DiscogsCredentials) -> DiscogsClient {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-test-removals") {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [DiscogsRemovalFixture.self]
            return DiscogsClient(oauth: oauth, credentials: credentials, session: URLSession(configuration: configuration))
        }
        #endif
        return DiscogsClient(oauth: oauth, credentials: credentials)
    }

    private func authenticated<T>(invalidateUnauthorized: Bool = true,
                                  _ operation: (DiscogsClient) async throws -> T) async throws -> T {
        guard let credentials, let oauth else { throw DiscogsClient.Failure.invalidResponse }
        let attempt = generation
        do {
            let value = try await operation(client(oauth: oauth, credentials: credentials))
            guard attempt == generation else { throw CancellationError() }
            return value
        } catch {
            if invalidateUnauthorized, attempt == generation { _ = sessionWasRevoked(error) }
            throw error
        }
    }

    func restore() async {
        defer { restoring = false }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-test-removals"),
           !ProcessInfo.processInfo.arguments.contains("--ui-test-keychain-read-fails"),
           !ProcessInfo.processInfo.arguments.contains("--ui-test-keychain-corrupt"), let oauth {
            let token = ProcessInfo.processInfo.arguments.contains("--ui-test-account-switch") ? "fixture-a" : "fixture"
            await connect(DiscogsCredentials(token: token, secret: "fixture"), oauth: oauth)
            return
        }
        #endif
        do {
            guard let credentials = try keychain.load(), let oauth else {
                retryingRestoration = false
                error = nil
                return
            }
            await connect(credentials, oauth: oauth)
        } catch {
            let failure = error as NSError
            if error is DecodingError || (failure.domain == NSOSStatusErrorDomain && failure.code == Int(errSecDecode)) {
                retryingRestoration = false
                self.error = "Accesso salvato non valido. Accedi di nuovo con Discogs."
            } else {
                retryingRestoration = true
                self.error = "Impossibile leggere l’accesso su questo iPhone. Riprova."
            }
        }
    }

    func signIn(switchingAccount: Bool = false) async {
        guard !loading else { return }
        guard let oauth else {
            error = "Le credenziali dell’app Discogs non sono configurate."
            return
        }
        #if DEBUG
        if switchingAccount && ProcessInfo.processInfo.arguments.contains("--ui-test-account-switch") {
            testSecondAccount.toggle()
            await connect(DiscogsCredentials(token: testSecondAccount ? "fixture-b" : "fixture-a", secret: "fixture"), oauth: oauth)
            return
        }
        #endif
        loading = true
        retryingRestoration = false
        error = nil
        let attempt = generation
        var stage = "request_token"
        defer { if attempt == generation { loading = false } }
        do {
            #if DEBUG
            if switchingAccount && ProcessInfo.processInfo.arguments.contains("--ui-test-switch-cancel") {
                stage = "authorization"
                throw NSError(domain: ASWebAuthenticationSessionErrorDomain,
                              code: ASWebAuthenticationSessionError.canceledLogin.rawValue)
            }
            #endif
            let requestToken = try await oauth.requestToken()
            guard attempt == generation else { return }
            stage = "authorization"
            let callbackURL = try await authorize(url: oauth.authorizationURL(for: requestToken), ephemeral: switchingAccount)
            guard attempt == generation else { return }
            stage = "callback_validation"
            let verifier = try oauth.verifier(from: callbackURL, requestToken: requestToken)
            stage = "access_token"
            let credentials = try await oauth.accessToken(requestToken: requestToken, verifier: verifier)
            stage = "identity"
            let identity = try await client(oauth: oauth, credentials: credentials).identity()
            guard attempt == generation else { return }
            stage = "keychain"
            try keychain.save(credentials)
            self.credentials = credentials
            self.identity = identity
            Task { await refreshProfile() }
            await loadCollection()
        } catch {
            guard attempt == generation else { return }
            let diagnostic = Self.loginDiagnostic(error)
            loginLog.error("Login failed: stage=\(stage, privacy: .public) category=\(diagnostic.category, privacy: .public) code=\(diagnostic.code, privacy: .public)")
            self.error = messageKey(for: error)
        }
    }

    private static func loginDiagnostic(_ error: Error) -> (category: String, code: Int) {
        if let failure = error as? DiscogsClient.Failure {
            if case .http(let status, _) = failure { return ("http", status) }
            return ("invalid_response", 0)
        }
        if error is DiscogsOAuth.CallbackError { return ("invalid_callback", 0) }
        if error is DecodingError { return ("decoding", 0) }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain { return ("network", nsError.code) }
        if nsError.domain == NSOSStatusErrorDomain { return ("keychain", nsError.code) }
        if nsError.domain == ASWebAuthenticationSessionErrorDomain { return ("authentication_session", nsError.code) }
        return ("other", 0)
    }

    @discardableResult
    func signOut() -> Bool {
        do {
            try keychain.remove()
        } catch {
            signOutFailure = true
            return false
        }
        generation += 1
        wantsRevision += 1
        webSession?.cancel()
        credentials = nil
        identity = nil
        profile = nil
        copies = []
        nextPage = 1
        progress = nil
        incomplete = false
        wantedIDs = nil
        wantedMasters = [:]
        error = nil
        loading = false
        savingRelease = false
        retryingRestoration = false
        return true
    }

    func search(_ query: String, page: Int = 1) async throws -> DiscogsClient.SearchPage {
        try await authenticated { try await $0.search(query, page: page) }
    }

    func versions(masterID: Int, page: Int) async throws -> DiscogsClient.VersionsPage {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-test-versions") {
            var cd = DiscogsClient.VersionsPage.Version(id: 103, title: "Midnight Blue", format: "Album", label: "Blue Note",
                catno: "7243 4 95335 2 3", country: "US", released: "1999", thumb: nil)
            cd.major_formats = ["CD"]
            return DiscogsClient.VersionsPage(pagination: .init(page: 1, pages: 1, items: 1), versions: [
                cd
            ])
        }
        #endif
        return try await authenticated { try await $0.versions(masterID: masterID, page: page) }
    }

    func wants() async throws -> [DiscogsClient.WantsPage.Want] {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-test-wants-race") {
            try await Task.sleep(nanoseconds: 25_000_000_000)
            return []
        }
        #endif
        guard let identity else { throw DiscogsClient.Failure.invalidResponse }
        return try await authenticated { client in
            var results: [DiscogsClient.WantsPage.Want] = []
            var page = 1
            repeat {
                let response = try await client.wants(username: identity.username, page: page)
                results.append(contentsOf: response.wants)
                page += 1
                if page > response.pagination.pages { break }
            } while true
            return results
        }
    }

    func refreshWants() async {
        let attempt = generation
        wantsRevision += 1
        let revision = wantsRevision
        do {
            let items = try await wants()
            guard attempt == generation, revision == wantsRevision else { return }
            wantedIDs = Set(items.map(\.id))
            wantedMasters = Dictionary(items.compactMap { item in
                item.basic_information.master_id.flatMap { $0 > 0 ? (item.id, $0) : nil }
            }, uniquingKeysWith: { first, _ in first })
        } catch {
            guard attempt == generation, revision == wantsRevision else { return }
            if let failure = error as? DiscogsClient.Failure,
               case .http(status: 401, message: _) = failure { return }
            wantedIDs = nil
            wantedMasters = [:]
        }
    }

    func refreshProfile() async {
        guard let credentials, let identity, let oauth else { return }
        let attempt = generation
        do {
            let result = try await client(oauth: oauth, credentials: credentials).profile(username: identity.username)
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ui-test-late-profile"), identity.id == -777 {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                testLateProfileArrived = true
            }
            #endif
            guard attempt == generation, result.id == identity.id else { return }
            profile = result
        } catch {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ui-test-late-revocation"), identity.id == -777 {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                testLateProfileArrived = true
            }
            #endif
            guard attempt == generation else { return }
            if sessionWasRevoked(error) { return }
            // Identity remains usable if the optional profile image cannot be loaded.
        }
    }

    typealias AddCopyResult = DiscogsCopyRecovery.Result
    private var copyRecovery: DiscogsCopyRecovery { DiscogsCopyRecovery(defaults: .standard) }

    func hasPendingCopy(releaseID: Int) -> Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-test-copy-timeout") {
            return copyRecovery.hasPending(account: -1, releaseID: releaseID)
        }
        #endif
        guard let identity else { return false }
        return copyRecovery.hasPending(account: identity.id, releaseID: releaseID)
    }

    func addCopy(releaseID: Int, folderID: Int) async -> AddCopyResult {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-test-copy-timeout") {
            UserDefaults.standard.set([11], forKey: "collection.pending.-1.\(releaseID)")
            testPendingRevision += 1
            return .uncertain
        }
        #endif
        guard !savingRelease, let credentials, let identity, let oauth else { return .unavailable }
        savingRelease = true
        let attempt = generation
        defer { if attempt == generation { savingRelease = false } }
        let result = await copyRecovery.add(client: client(oauth: oauth, credentials: credentials),
            username: identity.username, account: identity.id, releaseID: releaseID, folderID: folderID,
            maySubmit: { self.generation == attempt })
        guard attempt == generation else { return .unavailable }
        if case .revoked = result { _ = sessionWasRevoked(DiscogsClient.Failure.http(status: 401, message: nil)) }
        if case .added = result { await refreshAfterWrite(attempt: attempt) }
        guard attempt == generation else { return .unavailable }
        if case .revoked = result { _ = sessionWasRevoked(DiscogsClient.Failure.http(status: 401, message: nil)) }
        return result
    }

    func reconcileCopy(releaseID: Int) async -> AddCopyResult {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-test-copy-timeout"), copyRecovery.hasPending(account: -1, releaseID: releaseID) {
            return .found(12345)
        }
        #endif
        guard !savingRelease, let credentials, let identity, let oauth else { return .unavailable }
        savingRelease = true
        let attempt = generation
        defer { if attempt == generation { savingRelease = false } }
        let result = await copyRecovery.reconcile(client: client(oauth: oauth, credentials: credentials),
            username: identity.username, account: identity.id, releaseID: releaseID)
        guard attempt == generation else { return .unavailable }
        return result
    }

    func confirmReconciledCopy(releaseID: Int, instanceID: Int) async {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-test-copy-timeout") {
            copyRecovery.confirm(account: -1, releaseID: releaseID, instanceID: instanceID)
            testPendingRevision += 1
            return
        }
        #endif
        guard let identity else { return }
        let attempt = generation
        copyRecovery.confirm(account: identity.id, releaseID: releaseID, instanceID: instanceID)
        await refreshAfterWrite(attempt: attempt)
    }

    func clearPendingAfterUserCheck(releaseID: Int) {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-test-copy-timeout") {
            copyRecovery.clear(account: -1, releaseID: releaseID)
            testPendingRevision += 1
            return
        }
        #endif
        guard let identity else { return }
        copyRecovery.clear(account: identity.id, releaseID: releaseID)
        objectWillChange.send()
    }

    func addWant(releaseID: Int) async -> Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-test-search-editions") {
            wantsRevision += 1
            wantedIDs = (wantedIDs ?? []).union([releaseID])
            return true
        }
        #endif
        guard !savingRelease, let credentials, let identity, let oauth else { return false }
        savingRelease = true
        let attempt = generation
        wantsRevision += 1
        defer { if attempt == generation { savingRelease = false } }
        do {
            _ = try await client(oauth: oauth, credentials: credentials).addWant(username: identity.username, releaseID: releaseID)
            guard attempt == generation else { return false }
            await refreshWants()
            return attempt == generation
        } catch {
            guard attempt == generation else { return false }
            if sessionWasRevoked(error) { return false }
            wantsRevision += 1
            wantedIDs = nil
            wantedMasters = [:]
            return false
        }
    }

    func removeCopy(instanceID: Int) async -> Bool {
        guard !savingRelease, let copy = copies.first(where: { $0.instance_id == instanceID }),
              let folder = copy.folder_id, folder != 0, let credentials, let identity, let oauth else { return false }
        savingRelease = true
        let attempt = generation
        defer { if attempt == generation { savingRelease = false } }
        do {
            try await client(oauth: oauth, credentials: credentials).removeCopy(username: identity.username, folderID: folder, releaseID: copy.id, instanceID: instanceID)
            while loading && attempt == generation && !Task.isCancelled {
                try await Task.sleep(nanoseconds: 250_000_000)
            }
            guard attempt == generation, !Task.isCancelled else { return false }
            copies.removeAll { $0.instance_id == instanceID }
            return true
        } catch {
            guard attempt == generation else { return false }
            _ = sessionWasRevoked(error)
            return false
        }
    }

    func removeWant(releaseID: Int) async -> Bool {
        guard !savingRelease, let credentials, let identity, let oauth else { return false }
        savingRelease = true
        let attempt = generation
        wantsRevision += 1
        defer { if attempt == generation { savingRelease = false } }
        do {
            try await client(oauth: oauth, credentials: credentials).removeWant(username: identity.username, releaseID: releaseID)
            guard attempt == generation else { return false }
            wantsRevision += 1
            wantedIDs?.remove(releaseID)
            wantsChange += 1
            wantedMasters.removeValue(forKey: releaseID)
            return true
        } catch {
            guard attempt == generation else { return false }
            if sessionWasRevoked(error) { return false }
            await refreshWants()
            return false
        }
    }

    func release(id: Int) async throws -> DiscogsClient.Release {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-test-versions") {
            let isCD = id == 103
            let isMono = id == 101
            let fixtureMasterID = ProcessInfo.processInfo.arguments.contains("--ui-test-no-master") ? 0 : 99
            let payload: [String: Any] = [
                "id": id, "master_id": fixtureMasterID, "title": "Midnight Blue", "artists": [["name": "Kenny Burrell"]],
                "year": isCD ? 1999 : 1963, "country": "US",
                "formats": [["name": isCD ? "CD" : "Vinyl", "descriptions": isCD ? ["Album"] : ["LP", isMono ? "Mono" : "Stereo"]]],
                "labels": [["name": "Blue Note", "catno": isCD ? "7243 4 95335 2 3" : (isMono ? "BLP 4123" : "BST 84123")]],
                "tracklist": [["position": "1", "title": "Chitlins Con Carne"]]
            ]
            return try JSONDecoder().decode(DiscogsClient.Release.self, from: JSONSerialization.data(withJSONObject: payload))
        }
        #endif
        return try await authenticated { try await $0.release(id: id) }
    }

    func folderNames() async throws -> [Int: String] {
        guard let identity else { throw DiscogsClient.Failure.invalidResponse }
        let response = try await authenticated { try await $0.collectionFolders(username: identity.username) }
        return Dictionary(response.folders.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    }

    func collectionValue() async throws -> DiscogsClient.CollectionValue {
        guard let identity else { throw DiscogsClient.Failure.invalidResponse }
        return try await authenticated(invalidateUnauthorized: false) {
            try await $0.collectionValue(username: identity.username)
        }
    }

    func marketplaceStats(releaseID: Int) async throws -> DiscogsClient.MarketplaceStats {
        try await authenticated(invalidateUnauthorized: false) {
            try await $0.marketplaceStats(releaseID: releaseID)
        }
    }

    func priceSuggestions(releaseID: Int) async throws -> [String: DiscogsClient.MarketplacePrice?] {
        try await authenticated(invalidateUnauthorized: false) {
            try await $0.priceSuggestions(releaseID: releaseID)
        }
    }

    func fieldNames() async throws -> [Int: String] {
        guard let identity else { throw DiscogsClient.Failure.invalidResponse }
        let response = try await authenticated { try await $0.collectionFields(username: identity.username) }
        return Dictionary(response.fields.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    }

    func refresh() async {
        guard !loading else { return }
        loading = true
        let attempt = generation
        defer { if attempt == generation { loading = false } }
        await loadCollection()
    }

    private func refreshAfterWrite(attempt: Int) async {
        while loading && generation == attempt && !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        guard generation == attempt, !Task.isCancelled else { return }
        await refresh()
    }

    private func connect(_ credentials: DiscogsCredentials, oauth: DiscogsOAuth) async {
        loading = true
        let attempt = generation
        defer { if attempt == generation { loading = false } }
        do {
            let identity = try await client(oauth: oauth, credentials: credentials).identity()
            guard attempt == generation else { return }
            self.credentials = credentials
            self.identity = identity
            retryingRestoration = false
            Task { await refreshProfile() }
            await loadCollection()
        } catch let failure as DiscogsClient.Failure {
            guard attempt == generation else { return }
            if case .http(status: 401, message: _) = failure {
                do {
                    try keychain.remove()
                } catch {
                    retryingRestoration = true
                    self.error = "Impossibile rimuovere l’accesso da questo iPhone. Riprova."
                    return
                }
                retryingRestoration = false
            } else {
                retryingRestoration = true
            }
            error = messageKey(for: failure)
        } catch {
            guard attempt == generation else { return }
            retryingRestoration = true
            self.error = messageKey(for: error)
        }
    }

    private func loadCollection() async {
        guard let credentials, let identity, let oauth else { return }
        let generation = self.generation
        let client = client(oauth: oauth, credentials: credentials)
        let resuming = incomplete && nextPage > 1
        var loaded = resuming ? copies : []
        var page = resuming ? nextPage : 1
        do {
            repeat {
                let response = try await client.collectionPage(username: identity.username, page: page)
                guard generation == self.generation else { return }
                var instanceIDs = Set(loaded.map(\.instance_id))
                loaded.append(contentsOf: response.releases.filter { instanceIDs.insert($0.instance_id).inserted })
                copies = loaded
                progress = (loaded.count, response.pagination.items)
                page += 1
                nextPage = page
                if page > response.pagination.pages { break }
            } while true
            guard generation == self.generation else { return }
            progress = nil
            nextPage = 1
            incomplete = false
            error = nil
        } catch {
            guard generation == self.generation else { return }
            if sessionWasRevoked(error) { return }
            incomplete = true
            self.error = messageKey(for: error)
        }
    }

    private func messageKey(for error: Error) -> String {
        if DiscogsOAuth.isCancelled(error) { return DiscogsOAuth.cancelledMessage }
        if (error as NSError).domain == NSOSStatusErrorDomain {
            return "Impossibile salvare l’accesso su questo iPhone. Riprova."
        }
        if let failure = error as? DiscogsClient.Failure {
            if case .http(status: 401, message: _) = failure { return "Autorizzazione Discogs revocata. Ricollega l’account." }
            return failure.errorDescription ?? "Errore di connessione. Riprova."
        }
        if (error as NSError).domain == NSURLErrorDomain { return "Connessione assente. Controlla la rete e riprova." }
        if let failure = error as? DiscogsOAuth.CallbackError { return failure.errorDescription ?? "Errore di connessione. Riprova." }
        return "Errore di connessione. Riprova."
    }

    private func sessionWasRevoked(_ error: Error) -> Bool {
        guard let failure = error as? DiscogsClient.Failure,
              case .http(status: 401, message: _) = failure else { return false }
        guard signOut() else { return true }
        self.error = "Autorizzazione Discogs revocata. Ricollega l’account."
        return true
    }

    private func authorize(url: URL, ephemeral: Bool) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: "vinilea1") { [weak self] url, error in
                Task { @MainActor in
                    self?.webSession = nil
                    if let error { continuation.resume(throwing: error) }
                    else if let url { continuation.resume(returning: url) }
                    else { continuation.resume(throwing: DiscogsClient.Failure.invalidResponse) }
                }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = ephemeral
            webSession = session
            if !session.start() {
                webSession = nil
                continuation.resume(throwing: DiscogsClient.Failure.invalidResponse)
            }
        }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow) ?? ASPresentationAnchor()
    }
}

struct DiscogsRoot: View {
    @StateObject private var session = DiscogsSession()
    @State private var confirmSignOut = false
    @State private var confirmSwitch = false
    @State private var section: Sezione = .collezione
    @State private var indice = 0

    private var discs: [Disco] {
        session.copies.map { copy in
            let info = copy.basic_information
            return Disco(id: copy.id,
                         instanceID: copy.instance_id,
                         title: info.title,
                         artist: (info.artists ?? []).map(\.name).joined(separator: ", "),
                         format: (info.formats ?? []).map(\.name).joined(separator: ", "),
                         code: (info.labels ?? []).compactMap(\.catno).joined(separator: ", "),
                         cover: info.cover_image ?? "",
                         year: info.year ?? 0,
                         label: (info.labels ?? []).compactMap(\.name).joined(separator: ", "))
        }
    }

    var body: some View {
        Group {
            if session.restoring {
                SplashVinile()
            } else if let identity = session.identity {
                TabView(selection: $section) {
                    VStack(spacing: 0) {
                        if let progress = session.progress {
                            Text("Caricate \(progress.0) di \(progress.1) copie").font(.caption).padding(8)
                        }
                        if let error = session.error {
                            HStack {
                                Text(LocalizedStringKey(error)).font(.caption)
                                Button("Riprova") { Task { await session.refresh() } }
                            }.padding(8)
                        }
                        if session.copies.isEmpty && session.loading {
                            Spacer(); CaricamentoVinile(titolo: "Caricamento della collezione"); Spacer()
                        } else if session.copies.isEmpty && session.incomplete {
                            ContentUnavailableView("Collezione non disponibile", systemImage: "wifi.exclamationmark",
                                description: Text("Controlla la connessione e tocca Riprova."))
                        } else if session.copies.isEmpty {
                            ContentUnavailableView("Nessun disco in collezione", systemImage: "opticaldisc",
                                description: Text("I dischi aggiunti su Discogs compariranno qui."))
                        } else {
                            Collezione(dischi: discs, indice: $indice, account: identity.id).environmentObject(session)
                        }
                    }
                    .modifier(VisibilitaBarraSistema())
                    .tabItem { Label("Collezione", systemImage: Sezione.collezione.icon) }.tag(Sezione.collezione)
                    CercaDiscogs(session: session)
                        .modifier(VisibilitaBarraSistema())
                        .tabItem { Label("Cerca", systemImage: Sezione.cerca.icon) }.tag(Sezione.cerca)
                    WishlistDiscogs(session: session)
                        .modifier(VisibilitaBarraSistema())
                        .tabItem { Label("Wishlist", systemImage: Sezione.wishlist.icon) }.tag(Sezione.wishlist)
                    ProfileView(account: identity.id, username: identity.username, avatar: session.profile?.avatar_url,
                                count: session.copies.count, wants: session.wantedIDs?.count, valueSession: session,
                                incomplete: session.incomplete, loading: session.loading,
                                refresh: { Task { await session.refresh(); await session.refreshWants() } },
                                openCollection: { section = .collezione }, openWishlist: { section = .wishlist },
                                switchAccount: { confirmSwitch = true }, signOut: { confirmSignOut = true })
                        .task { await session.refreshWants() }
                        .modifier(VisibilitaBarraSistema())
                        .tabItem { Label("Profilo", systemImage: Sezione.profilo.icon) }.tag(Sezione.profilo)
                }
                .id(identity.id)
                .modifier(NavigazioneAdattiva(selection: $section))

            } else {
                AccessoDiscogsView(loading: session.loading, error: session.error, retryRestore: session.retryingRestoration) {
                    Task {
                        if session.retryingRestoration { await session.restore() }
                        else { await session.signIn() }
                    }
                }
            }
        }
        .tint(ciliegia)
        .background(carta.ignoresSafeArea())
        .foregroundStyle(inchiostro)
        #if DEBUG
        .overlay(alignment: .topLeading) {
            if ProcessInfo.processInfo.arguments.contains("--ui-test-late-profile") || ProcessInfo.processInfo.arguments.contains("--ui-test-late-revocation") {
                Text(verbatim: "fixture-profile-\(session.profile?.id ?? 0)-late-\(session.testLateProfileArrived)")
                    .font(.caption2).accessibilityIdentifier("fixture-profile-state")
            }
        }
        #endif
        .task { await session.restore() }
        .alert("Vuoi uscire da questo iPhone?", isPresented: $confirmSignOut) {
            Button("Esci", role: .destructive) { _ = session.signOut() }
            Button("Annulla", role: .cancel) {}
        } message: {
            Text("La tua collezione rimane su Discogs.")
        }
        .alert("Cambiare account?", isPresented: $confirmSwitch) {
            Button("Cambia account", role: .destructive) {
                guard session.signOut() else { return }
                section = .collezione
                indice = 0
                Task { await session.signIn(switchingAccount: true) }
            }
            Button("Annulla", role: .cancel) {}
        } message: {
            Text("La sessione corrente verrà chiusa su questo iPhone. Potrai accedere con un altro account su Discogs.")
        }
        .alert("Uscita non completata", isPresented: $session.signOutFailure) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Impossibile rimuovere l’accesso da questo iPhone. Riprova.")
        }
    }
}

struct AccessoDiscogsView: View {
    let loading: Bool
    let error: String?
    var retryRestore = false
    let signIn: () -> Void
    var loadSamples = true
    @State private var examples: [Disco] = (0..<4).map {
        Disco(id: -1 - $0, instanceID: nil, title: "", artist: "", format: "", code: "", cover: "", year: 0)
    }
    @State private var showingDiscogsExamples = false
    @State private var selectedExample = 0
    @State private var selectedDetail: Disco?
    @StateObject private var demoSession = DiscogsSession()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var horizontalMargin: CGFloat = 20

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text("Vinile").font(.custom("Georgia", size: 24, relativeTo: .title2))
                        Text("A1").font(.system(size: 16, weight: .bold, design: .monospaced))
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Vinile A1")
                    .padding(.bottom, 18)
                    Rectangle().fill(Color(red: 0.804, green: 0.753, blue: 0.686)).frame(height: 1)

                    BancoView(disco: examples[selectedExample], seguente: examples[(selectedExample + 1) % examples.count],
                              posizione: selectedExample, caricato: false, riduci: reduceMotion,
                              sfoglia: { delta in selectedExample = (selectedExample + delta + examples.count) % examples.count },
                              tasto: { selectedExample = $0 },
                              dettagli: { openExample(at: selectedExample) }, sulPiatto: {},
                              rotazioneLibera: true,
                              dettagliSeguente: { openExample(at: (selectedExample + 1) % examples.count) })
                        .aspectRatio(1.2, contentMode: .fit)
                        .frame(maxWidth: 312)
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Banco dimostrativo")
                        .accessibilityValue(showingDiscogsExamples ? examples[selectedExample].title : "")
                        .accessibilityHint("Trascina il Banco per ruotarlo. Scorri sulle copertine per cambiare disco.")
                        .accessibilityAdjustableAction { direction in
                            if direction == .increment { selectedExample = (selectedExample + 1) % examples.count }
                            if direction == .decrement { selectedExample = (selectedExample + examples.count - 1) % examples.count }
                        }
                        .accessibilityAction(named: Text("Apri edizione")) { openExample(at: selectedExample) }
                        .padding(.top, 42)

                    Text("Il tuo jukebox")
                        .font(.custom("Georgia", size: 37, relativeTo: .largeTitle))
                        .padding(.top, 44)
                    Text("Accedi con Discogs per sfogliare i tuoi dischi e ritrovare le edizioni in wishlist.")
                        .font(.custom("HelveticaNeue", size: 16, relativeTo: .body))
                        .padding(.top, 18)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 36)
                    Button(action: signIn) {
                        Text(retryRestore ? LocalizedStringKey("Riprova") : error == DiscogsOAuth.cancelledMessage
                             ? LocalizedStringKey("Riprova con Discogs") : LocalizedStringKey("Accedi con Discogs"))
                            .font(.custom("HelveticaNeue-Medium", size: 17, relativeTo: .body))
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .foregroundStyle(.white)
                    .background(smalto, in: RoundedRectangle(cornerRadius: 6))
                    .disabled(loading)
                    .opacity(loading ? 0.7 : 1)
                    if loading {
                        CaricamentoVinile(titolo: "Connessione a Discogs").padding(.top, 10)
                    }
                    if let error {
                        Text(LocalizedStringKey(error)).font(.footnote)
                            .foregroundStyle(ciliegia).padding(.top, 10)
                    }
                    Text("Autorizzazione su discogs.com")
                        .font(.custom("HelveticaNeue", size: 14, relativeTo: .footnote))
                        .foregroundStyle(Color(red: 0.408, green: 0.353, blue: 0.314))
                        .padding(.top, 20)
                    Link("Crea un account Discogs", destination: URL(string: "https://www.discogs.com/register")!)
                        .font(.custom("HelveticaNeue", size: 15, relativeTo: .body)).foregroundStyle(ciliegia).underline()
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    Link("Recupera la password", destination: URL(string: "https://www.discogs.com/forgot_password")!)
                        .font(.custom("HelveticaNeue", size: 15, relativeTo: .body)).foregroundStyle(ciliegia).underline()
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    if showingDiscogsExamples {
                        Link("Data provided by Discogs.", destination: URL(string: "https://www.discogs.com")!)
                            .font(.footnote).underline()
                            .frame(minHeight: 44)
                    }
                }
                .padding(.horizontal, min(horizontalMargin, 28))
                .padding(.top, 5)
                .padding(.bottom, 8)
                .frame(minHeight: geometry.size.height, alignment: .top)
            }
        }
        .fullScreenCover(item: $selectedDetail) { disc in
            NavigationStack {
                DettaglioView(disco: disc, session: demoSession, publicClient: publicClient, demo: true)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Chiudi") { selectedDetail = nil }
                        }
                    }
            }
            .tint(ciliegia)
        }
        .task {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ui-test-demo-fixture"),
               let url = Bundle.main.url(forResource: "Catalogo", withExtension: "json"),
               let data = try? Data(contentsOf: url),
               let discs = try? JSONDecoder().decode([Disco].self, from: data), discs.count >= 4 {
                examples = Array(discs.prefix(4))
                showingDiscogsExamples = true
                return
            }
            #endif
            if loadSamples { await loadExamples() }
        }
    }

    private var publicClient: DiscogsClient? {
        guard let key = Bundle.main.object(forInfoDictionaryKey: "DiscogsConsumerKey") as? String,
              let secret = Bundle.main.object(forInfoDictionaryKey: "DiscogsConsumerSecret") as? String,
              !key.isEmpty, !secret.isEmpty, !key.contains("$("), !secret.contains("$(") else { return nil }
        return DiscogsClient(authorization: "Discogs key=\(key), secret=\(secret)")
    }

    private func openExample(at index: Int) {
        guard showingDiscogsExamples, examples[index].id > 0 else { return }
        selectedDetail = examples[index]
    }

    private func loadExamples() async {
        guard let client = publicClient else { return }
        let query = ["jazz", "soul", "rock", "blues", "folk"].randomElement()!
        guard let results = try? await client.featuredReleases(query: query, page: Int.random(in: 1...5)),
              !Task.isCancelled else { return }
        let previousTitles = Set(UserDefaults.standard.stringArray(forKey: "loginExampleTitles") ?? [])
        var seenIDs = Set<Int>()
        var seenTitles = Set<String>()
        var seenMasters = Set<Int>()
        let candidates = results.shuffled().filter { item in
            guard let cover = item.cover_image, let url = URL(string: cover), url.scheme == "https",
                  !cover.contains("spacer.gif") else { return false }
            let title = item.title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            guard !title.isEmpty, !seenIDs.contains(item.id), !seenTitles.contains(title) else { return false }
            if let master = item.master_id, master > 0, seenMasters.contains(master) { return false }
            seenIDs.insert(item.id)
            seenTitles.insert(title)
            if let master = item.master_id, master > 0 { seenMasters.insert(master) }
            return true
        }
        let fresh = candidates.filter {
            !previousTitles.contains($0.title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current))
        }
        let chosen = Array((fresh.count >= 4 ? fresh : candidates).prefix(4))
        guard chosen.count == 4 else { return }
        examples = chosen.map {
            let parts = $0.title.components(separatedBy: " - ")
            return Disco(id: $0.id, instanceID: nil,
                         title: parts.count > 1 ? parts.dropFirst().joined(separator: " - ") : $0.title,
                         artist: parts.count > 1 ? parts[0] : "", format: ($0.format ?? []).joined(separator: ", "),
                         code: $0.catno ?? "", cover: $0.cover_image ?? "", year: Int($0.year ?? "") ?? 0)
        }
        UserDefaults.standard.set(chosen.map { $0.title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current) },
                                  forKey: "loginExampleTitles")
        showingDiscogsExamples = true
    }
}

enum Sezione: String, CaseIterable {
    case collezione = "Collezione", cerca = "Cerca", wishlist = "Wishlist", profilo = "Profilo"
    var icon: String {
        switch self {
        case .collezione: "record.circle"
        case .cerca: "magnifyingglass"
        case .wishlist: "bookmark"
        case .profilo: "person"
        }
    }
}

private struct NavigazioneLateraleKey: EnvironmentKey {
    static let defaultValue = false
}

struct DivisioneDuo {
    let asse: Axis
    let centro: CGFloat
}

private struct DivisioneDuoKey: EnvironmentKey {
    static let defaultValue: DivisioneDuo? = nil
}

extension EnvironmentValues {
    var divisioneDuo: DivisioneDuo? {
        get { self[DivisioneDuoKey.self] }
        set { self[DivisioneDuoKey.self] = newValue }
    }

    var duoAperto: Bool { divisioneDuo != nil }

    var barraSulBordoDestro: Bool {
        if #available(iOS 27.1, *) { return toolbarVerticalEdge == .trailing }
        return false
    }

    var navigazioneLaterale: Bool {
        get { self[NavigazioneLateraleKey.self] }
        set { self[NavigazioneLateraleKey.self] = newValue }
    }
}

struct VisibilitaBarraSistema: ViewModifier {
    @Environment(\.navigazioneLaterale) private var laterale

    func body(content: Content) -> some View {
        content.toolbar(laterale ? .hidden : .visible, for: .tabBar)
    }
}

struct NavigazioneAdattiva: ViewModifier {
    @Environment(\.barraSulBordoDestro) private var barraSulBordoDestro
    @Environment(\.horizontalSizeClass) private var larghezza
    @Environment(\.verticalSizeClass) private var altezza
    @Binding var selection: Sezione

    func body(content: Content) -> some View {
        GeometryReader { geometry in
            if DispositivoApp.isDuo {
                let divisione = divisione(per: geometry)
                let impilati = divisione?.asse == .vertical
                let altezzaBarra = divisione.map { geometry.frame(in: .global).maxY - $0.centro }
                let margineBarra = impilati && selection != .profilo ? 0 : larghezzaNavigazioneLaterale
                ZStack(alignment: .bottomTrailing) {
                    content
                        .environment(\.navigazioneLaterale, true)
                        .environment(\.divisioneDuo, divisione)
                        .padding(.trailing, margineBarra)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    BarraLaterale(selection: $selection)
                        .frame(height: impilati ? max(0, altezzaBarra ?? 0) : geometry.size.height)
                        .ignoresSafeArea(.container, edges: barraSulBordoDestro ? .bottom : [])
                }
                .ignoresSafeArea(.container, edges: barraSulBordoDestro ? .trailing : [])
            } else {
                content.environment(\.navigazioneLaterale, false)
            }
        }
    }

    private func divisione(per geometry: GeometryProxy) -> DivisioneDuo? {
        guard larghezza == .regular, altezza == .regular else { return nil }
        let frame = geometry.frame(in: .global)
        let inset = geometry.safeAreaInsets
        let larghezzaDisplay = frame.width + inset.leading + inset.trailing
        let altezzaDisplay = frame.height + inset.top + inset.bottom
        if altezzaDisplay > larghezzaDisplay {
            return DivisioneDuo(asse: .vertical, centro: frame.minY - inset.top + altezzaDisplay / 2)
        }
        return DivisioneDuo(asse: .horizontal, centro: frame.minX - inset.leading + larghezzaDisplay / 2)
    }
}

struct PannelliDuo<Primo: View, Dettaglio: View>: View {
    let divisione: DivisioneDuo
    @ViewBuilder let primo: () -> Primo
    @ViewBuilder let dettaglio: () -> Dettaglio

    private let separatore = coloreTema(chiaro: UIColor(red: 0.80, green: 0.75, blue: 0.69, alpha: 1),
                                       scuro: UIColor(red: 0.39, green: 0.34, blue: 0.31, alpha: 1))

    var body: some View {
        GeometryReader { geometry in
            let frame = geometry.frame(in: .global)
            if divisione.asse == .vertical {
                VStack(spacing: 0) {
                    primo()
                        .frame(maxWidth: .infinity)
                        .frame(height: max(0, min(frame.height, divisione.centro - frame.minY)))
                        .overlay(alignment: .bottom) {
                            separatore.frame(height: 1).allowsHitTesting(false).accessibilityHidden(true)
                        }
                    dettaglio()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.trailing, larghezzaNavigazioneLaterale)
                }
            } else {
                HStack(spacing: 0) {
                    primo()
                        .frame(maxHeight: .infinity)
                        .frame(width: max(0, min(frame.width, divisione.centro - frame.minX)))
                        .overlay(alignment: .trailing) {
                            separatore.frame(width: 1).padding(.vertical, 28)
                                .allowsHitTesting(false).accessibilityHidden(true)
                        }
                    dettaglio()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }
}

private struct BarraLaterale: View {
    @Binding var selection: Sezione
    private let panel = coloreTema(chiaro: UIColor(red: 1, green: 0.9765, blue: 0.9373, alpha: 1), scuro: UIColor(red: 0.18, green: 0.16, blue: 0.15, alpha: 1))
    private let separator = coloreTema(chiaro: UIColor(red: 0.8039, green: 0.7529, blue: 0.6863, alpha: 1), scuro: UIColor(red: 0.39, green: 0.34, blue: 0.31, alpha: 1))
    private let selected = coloreTema(chiaro: UIColor(red: 0.9176, green: 0.8784, blue: 0.8196, alpha: 1), scuro: UIColor(red: 0.29, green: 0.25, blue: 0.23, alpha: 1))
    private let secondary = coloreTema(chiaro: UIColor(red: 0.4039, green: 0.3529, blue: 0.3137, alpha: 1), scuro: UIColor(red: 0.77, green: 0.71, blue: 0.65, alpha: 1))

    var body: some View {
        VStack(spacing: 8) {
            Spacer(minLength: 0)
            ForEach(Sezione.allCases, id: \.self) { item in
                Button { selection = item } label: {
                    VStack(spacing: 4) {
                        Image(systemName: item.icon)
                            .font(.system(size: 22, weight: .regular))
                            .frame(height: 22)
                        Text(LocalizedStringKey(item.rawValue))
                            .font(.caption2)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .contentShape(Rectangle())
                    .background {
                        RoundedRectangle(cornerRadius: 11)
                            .fill(selection == item ? selected : .clear)
                            .padding(.horizontal, 3)
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(selection == item ? ciliegia : secondary)
                .accessibilityLabel(LocalizedStringKey(item.rawValue))
                .accessibilityIdentifier("side-nav-\(item.rawValue)")
                .accessibilityAddTraits(selection == item ? .isSelected : [])
            }
        }
        .padding(.horizontal, 3)
        .padding(.bottom, 40)
        .frame(width: larghezzaNavigazioneLaterale)
        .frame(maxHeight: .infinity)
        .background(panel.ignoresSafeArea(edges: [.top, .bottom, .trailing]))
        .overlay(alignment: .leading) { separator.frame(width: 1).ignoresSafeArea(edges: [.top, .bottom]) }
    }
}

struct CercaDiscogs: View {
    @ObservedObject var session: DiscogsSession
    @Environment(\.duoAperto) private var duoOpen
    @Environment(\.divisioneDuo) private var divisioneDuo
    @State private var query = ""
    @State private var submitted = ""
    @State private var results: [DiscogsClient.SearchPage.Result] = []
    @State private var selected: Int?
    @State private var page = 0
    @State private var pages = 0
    @State private var loading = false
    @State private var error: String?
    @State private var requestID = UUID()
    @State private var navigationIdentity = UUID()
    @State private var detailIdentity = UUID()
    @State private var recent: [String] = []
    #if DEBUG
    @State private var testPageTwoAttempts = 0
    #endif

    private var recentKey: String { "search.recent.\(session.identity?.id ?? 0)" }

    var body: some View {
        Group {
            Group {
                if let divisioneDuo {
                    PannelliDuo(divisione: divisioneDuo) {
                        searchList
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier("search-list-panel")
                    } dettaglio: {
                        searchDetail
                    }
                } else {
                    NavigationSplitView {
                        searchList.navigationSplitViewColumnWidth(min: 320, ideal: 440, max: 500)
                    } detail: { searchDetail }
                    .navigationSplitViewStyle(.balanced)
                }
            }
            .id(navigationIdentity)
            .task(id: session.identity?.id) {
                recent = UserDefaults.standard.stringArray(forKey: recentKey) ?? []
                await session.refreshWants()
            }
        }
    }

    @ViewBuilder private var searchList: some View {
        if duoOpen {
            VStack(spacing: 0) {
                RicercaDuoBar(query: $query, onSubmit: startSearch)
                    .frame(height: 56)
                    .padding(.horizontal, 12)
                    .padding(.top, 16)
                searchRows
            }
            .background(carta)
        } else {
            searchRows
                .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Artista, titolo o catalogo")
                .onSubmit(of: .search) { startSearch() }
        }
    }

    private var searchRows: some View {
            List(selection: $selected) {
                if submitted.isEmpty && query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !recent.isEmpty {
                    Section("Ricerche recenti") {
                        ForEach(recent, id: \.self) { term in
                            Button { query = term; startSearch() } label: {
                                Label(term, systemImage: "clock.arrow.circlepath")
                            }
                        }
                    }
                    .listRowBackground(carta)
                }
                if loading && results.isEmpty { CaricamentoVinile(titolo: "Ricerca su Discogs").listRowBackground(carta) }
                if let error {
                    Text(LocalizedStringKey(error)).listRowBackground(carta)
                    Button("Riprova") { Task { await loadPage(page == 0 ? 1 : page + 1, id: requestID) } }.listRowBackground(carta)
                }
                if !submitted.isEmpty && !loading && error == nil && results.isEmpty {
                    Text("Nessuna edizione trovata").listRowBackground(carta)
                }
                if !results.isEmpty && (session.incomplete || session.loading || session.wantedIDs == nil) {
                    Text("Stato della raccolta non completo").font(.footnote).foregroundStyle(.secondary).listRowBackground(carta)
                }
                ForEach(results) { result in
                    Group {
                        if duoOpen {
                            Button { selected = result.id; detailIdentity = UUID() } label: { searchRow(result) }
                                .buttonStyle(.plain)
                        } else {
                            NavigationLink(value: result.id) { searchRow(result) }
                        }
                    }
                    .listRowBackground(duoOpen && selected == result.id ? selezioneTema : carta)
                }
                if page > 0 && page < pages && error == nil {
                    Button("Carica altri risultati") { Task { await loadPage(page + 1, id: requestID) } }
                        .disabled(loading)
                        .listRowBackground(carta)
                }
                if loading && !results.isEmpty { CaricamentoVinile(titolo: "Caricamento dei risultati").listRowBackground(carta) }
            }
            .navigationTitle("Cerca su Discogs")
            .modifier(BarraNavigazioneCarta())
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(carta)
            .onChange(of: query) { _, value in
                let edited = value.trimmingCharacters(in: .whitespacesAndNewlines)
                let hasActiveContent = !submitted.isEmpty || !results.isEmpty || selected != nil || loading || error != nil
                if edited != submitted && hasActiveContent {
                    requestID = UUID(); submitted = ""; results = []; selected = nil
                    page = 0; pages = 0; error = nil; loading = false
                    detailIdentity = UUID()
                }
            }
    }

    private func searchRow(_ result: DiscogsClient.SearchPage.Result) -> some View {
        SearchResultRow(result: result, copies: session.copies.filter { $0.id == result.id }.count,
                        wanted: session.wantedIDs.map { $0.contains(result.id) },
                        otherOwned: result.master_id.map { master in master > 0 && session.copies.contains { $0.id != result.id && $0.basic_information.master_id == master } } ?? false,
                        otherWanted: result.master_id.map { master in master > 0 && session.wantedMasters.contains { $0.key != result.id && $0.value == master } } ?? false,
                        statusComplete: !session.incomplete && !session.loading && session.wantedIDs != nil)
    }

    private var searchDetail: some View {
            NavigationStack {
                if let result = results.first(where: { $0.id == selected }) {
                    DettaglioView(disco: result.disco, session: session, searchMasterID: result.master_id,
                        onSearchAgain: { query = ""; selected = nil; navigationIdentity = UUID() },
                        onReturnToResults: { selected = nil; navigationIdentity = UUID() })
                } else {
                    ContentUnavailableView("Seleziona un’edizione", systemImage: "opticaldisc")
                        .frame(maxWidth: .infinity, maxHeight: .infinity).background(carta)
                }
            }
            .id(detailIdentity)
    }

    private func startSearch() {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        submitted = term
        recent.removeAll { $0.localizedCaseInsensitiveCompare(term) == .orderedSame }
        recent.insert(term, at: 0)
        recent = Array(recent.prefix(10))
        UserDefaults.standard.set(recent, forKey: recentKey)
        results = []; selected = nil; page = 0; pages = 0; error = nil; loading = false
        #if DEBUG
        testPageTwoAttempts = 0
        #endif
        requestID = UUID()
        let id = requestID
        Task { await loadPage(1, id: id) }
    }

    @MainActor private func loadPage(_ requestedPage: Int, id: UUID) async {
        guard id == requestID, !loading else { return }
        loading = true; error = nil
        defer { if id == requestID { loading = false } }
        do {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ui-test-search-pages") {
                if requestedPage == 2 && testPageTwoAttempts == 0 {
                    testPageTwoAttempts += 1
                    throw URLError(.networkConnectionLost)
                }
                let first = DiscogsClient.SearchPage.Result(id: 401, title: "Prima stampa", master_id: nil,
                    year: "1963", format: ["LP"], catno: "BLP 4123", cover_image: nil)
                let second = DiscogsClient.SearchPage.Result(id: 402, title: "Seconda stampa", master_id: nil,
                    year: "1966", format: ["LP"], catno: "BST 84123", cover_image: nil)
                let response = DiscogsClient.SearchPage(pagination: .init(page: requestedPage, pages: 2, items: 2),
                    results: requestedPage == 1 ? [first] : [first, second, second])
                appendPage(response, requestedPage: requestedPage)
                return
            }
            if ProcessInfo.processInfo.arguments.contains("--ui-test-search-race") {
                let term = submitted
                if term == "Slow" { try await Task.sleep(nanoseconds: 8_000_000_000) }
                guard id == requestID else { return }
                results = [DiscogsClient.SearchPage.Result(id: term == "Slow" ? 301 : 302,
                    title: term == "Slow" ? "Slow Album" : "Fast Album", master_id: nil,
                    year: "1963", format: ["LP"], catno: term == "Slow" ? "SLOW" : "FAST", cover_image: nil)]
                page = 1; pages = 1
                return
            }
            if ProcessInfo.processInfo.arguments.contains("--ui-test-search-editions") {
                let noSearchMaster = ProcessInfo.processInfo.arguments.contains("--ui-test-master-zero") || ProcessInfo.processInfo.arguments.contains("--ui-test-no-master")
                let fixtureMasterID = noSearchMaster ? 0 : 99
                var mono = DiscogsClient.SearchPage.Result(id: 101, title: "Kenny Burrell - Midnight Blue", master_id: fixtureMasterID,
                    year: "1963", format: ["Vinyl", "LP", "Mono"], catno: "BLP 4123", cover_image: nil)
                mono.country = "US"; mono.label = ["Blue Note"]
                var stereo = DiscogsClient.SearchPage.Result(id: 102, title: "Kenny Burrell - Midnight Blue", master_id: fixtureMasterID,
                    year: "1963", format: ["Vinyl", "LP", "Stereo"], catno: "BST 84123", cover_image: nil)
                stereo.country = "US"; stereo.label = ["Blue Note"]
                results = [mono, stereo]; page = 1; pages = 1
                return
            }
            if ProcessInfo.processInfo.arguments.contains("--ui-test-banco"),
               let url = Bundle.main.url(forResource: "Catalogo", withExtension: "json"),
               let data = try? Data(contentsOf: url),
               let discs = try? JSONDecoder().decode([Disco].self, from: data) {
                results = discs.filter { ($0.title + " " + $0.artist + " " + $0.code).localizedStandardContains(submitted) }
                    .map { DiscogsClient.SearchPage.Result(id: $0.id, title: $0.title, master_id: nil,
                        year: String($0.year), format: [$0.format], catno: $0.code, cover_image: $0.cover) }
                page = 1; pages = 1
                return
            }
            #endif
            let response = try await session.search(submitted, page: requestedPage)
            guard id == requestID else { return }
            appendPage(response, requestedPage: requestedPage)
        } catch {
            guard id == requestID else { return }
            self.error = "Impossibile cercare su Discogs. Riprova."
        }
    }

    private func appendPage(_ response: DiscogsClient.SearchPage, requestedPage: Int) {
        var known = Set(results.map(\.id))
        results.append(contentsOf: response.results.filter {
            ($0.type == nil || $0.type == "release") && known.insert($0.id).inserted
        })
        page = response.pagination?.page ?? requestedPage
        pages = response.pagination?.pages ?? requestedPage
    }
}

extension DiscogsClient.SearchPage.Result {
    var disco: Disco {
        let parts = title.components(separatedBy: " - ")
        return Disco(id: id, instanceID: nil,
                     title: parts.count > 1 ? parts.dropFirst().joined(separator: " - ") : title,
                     artist: parts.count > 1 ? parts[0] : "", format: (format ?? []).joined(separator: ", "),
                     code: catno ?? "", cover: cover_image ?? "", year: Int(year ?? "") ?? 0,
                     label: (label ?? []).joined(separator: ", "))
    }
}

struct SearchResultRow: View {
    let result: DiscogsClient.SearchPage.Result
    let copies: Int
    let wanted: Bool?
    let otherOwned: Bool
    let otherWanted: Bool
    let statusComplete: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            AsyncImage(url: URL(string: result.thumb.flatMap { $0.isEmpty ? nil : $0 } ?? result.cover_image ?? "")) { phase in
                if let image = phase.image { image.resizable().scaledToFill() }
                else { Rectangle().fill(Color.secondary.opacity(0.12)).overlay(Image(systemName: "opticaldisc").foregroundStyle(.secondary)) }
            }
            .frame(width: 56, height: 56).clipped().accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(result.title).font(.body)
                Text([result.year ?? "", result.country ?? "", (result.format ?? []).joined(separator: ", "), result.catno ?? ""]
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                if copies > 0 { Text("In collezione").font(.caption).foregroundStyle(ciliegia) }
                if wanted == true { Text("In wishlist").font(.caption).foregroundStyle(ciliegia) }
                if statusComplete && copies == 0 && wanted == false {
                    Text("Stampa fuori collezione e wishlist").font(.caption).foregroundStyle(.secondary)
                }
                if otherOwned { Text("Altra edizione in collezione").font(.caption).foregroundStyle(.secondary) }
                if otherWanted { Text("Altra edizione in wishlist").font(.caption).foregroundStyle(.secondary) }
            }
        }
        .padding(.vertical, 4)
    }
}

private struct RicercaDuoBar: UIViewRepresentable {
    @Environment(\.locale) private var locale
    @Binding var query: String
    let onSubmit: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UISearchBar {
        let bar = UISearchBar()
        bar.searchBarStyle = .minimal
        bar.searchTextField.backgroundColor = UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(red: 0.25, green: 0.22, blue: 0.20, alpha: 1) : UIColor(red: 0.94, green: 0.91, blue: 0.86, alpha: 1)
        }
        bar.searchTextField.layer.cornerRadius = 10
        bar.searchTextField.clipsToBounds = true
        bar.placeholder = String(localized: "Artista, titolo o catalogo", locale: locale)
        bar.delegate = context.coordinator
        return bar
    }

    func updateUIView(_ bar: UISearchBar, context: Context) {
        context.coordinator.parent = self
        bar.placeholder = String(localized: "Artista, titolo o catalogo", locale: locale)
        if bar.text != query { bar.text = query }
    }

    final class Coordinator: NSObject, UISearchBarDelegate {
        var parent: RicercaDuoBar
        init(_ parent: RicercaDuoBar) { self.parent = parent }
        func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) { parent.query = searchText }
        func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
            parent.onSubmit()
            searchBar.resignFirstResponder()
        }
    }
}

struct WishlistDiscogs: View {
    @ObservedObject var session: DiscogsSession
    @Environment(\.duoAperto) private var duoOpen
    @Environment(\.divisioneDuo) private var divisioneDuo
    @State private var wants: [DiscogsClient.WantsPage.Want] = []
    @State private var selected: Int?
    @State private var loading = false
    @State private var loaded = false
    @State private var error: String?
    @State private var loadID = UUID()
    @State private var navigationIdentity = UUID()

    var body: some View {
        Group {
            Group {
                if let divisioneDuo {
                    PannelliDuo(divisione: divisioneDuo) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Wishlist").font(.system(.largeTitle, design: .serif)).padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 12)
                            wishlistList
                        }
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .background(carta)
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier("wishlist-list-panel")
                    } dettaglio: {
                        NavigationStack { wishlistDetail }.id(selected)
                    }
                } else {
                    NavigationSplitView {
                        wishlistList.navigationSplitViewColumnWidth(min: 320, ideal: 440, max: 500)
                    } detail: { wishlistDetail }
                    .navigationSplitViewStyle(.balanced)
                }
            }
            .id(navigationIdentity)
            .task { if !loaded { await load() } }
            .onChange(of: session.wantedIDs) { _, _ in Task { await load() } }
            .onChange(of: session.wantsChange) { _, _ in Task { await load() } }
        }
    }

    private var wishlistList: some View {
            List(selection: $selected) {
                if loading { CaricamentoVinile(titolo: "Caricamento della wishlist").listRowBackground(carta) }
                if let error {
                    Text(LocalizedStringKey(error)).listRowBackground(carta)
                    Button("Riprova") { Task { await load() } }.listRowBackground(carta)
                }
                if loaded && wants.isEmpty && error == nil { Text("La wishlist è vuota").listRowBackground(carta) }
                ForEach(wants) { want in
                    let info = want.basic_information
                    Group {
                        if duoOpen {
                            Button { selected = want.id } label: { wantRow(info) }.buttonStyle(.plain)
                        } else {
                            NavigationLink(value: want.id) { wantRow(info) }
                        }
                    }
                    .listRowBackground(duoOpen && selected == want.id ? selezioneTema : carta)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(carta)
            .navigationTitle("Wishlist").refreshable { await load() }
            .modifier(BarraNavigazioneCarta())
    }

    private func wantRow(_ info: DiscogsClient.CollectionItem.Information) -> some View {
        HStack(spacing: 12) {
            MiniaturaCopertina(url: info.thumb.flatMap { $0.isEmpty ? nil : $0 } ?? info.cover_image ?? "")
            VStack(alignment: .leading) {
                Text(info.title)
                Text((info.artists ?? []).map(\.name).joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var wishlistDetail: some View {
            if let want = wants.first(where: { $0.id == selected }) {
                let info = want.basic_information
                DettaglioView(disco: Disco(id: want.id, instanceID: nil, title: info.title,
                    artist: (info.artists ?? []).map(\.name).joined(separator: ", "),
                    format: (info.formats ?? []).map(\.name).joined(separator: ", "),
                    code: (info.labels ?? []).compactMap(\.catno).joined(separator: ", "),
                    cover: info.cover_image ?? "", year: info.year ?? 0), session: session, inWishlist: true,
                    onReturnToResults: { selected = nil; navigationIdentity = UUID() }, returnLabel: "Alla wishlist")
            } else {
                ContentUnavailableView("Seleziona un’edizione", systemImage: "opticaldisc")
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(carta)
            }
    }

    @MainActor private func load() async {
        let request = UUID()
        loadID = request
        loading = true; error = nil
        defer { if loadID == request { loading = false; loaded = true } }
        do {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ui-test-banco"),
               let url = Bundle.main.url(forResource: "Catalogo", withExtension: "json"),
               let data = try? Data(contentsOf: url),
               let discs = try? JSONDecoder().decode([Disco].self, from: data) {
                wants = discs.prefix(4).map { disc in
                    DiscogsClient.WantsPage.Want(id: disc.id, basic_information:
                        DiscogsClient.CollectionItem.Information(title: disc.title, year: disc.year,
                            artists: [.init(name: disc.artist)], labels: [.init(catno: disc.code, name: disc.label)],
                            formats: [.init(name: disc.format)], cover_image: disc.cover))
                }
                return
            }
            #endif
            let found = try await session.wants()
            guard loadID == request else { return }
            wants = found
            if !found.contains(where: { $0.id == selected }) { selected = nil }
        } catch { if loadID == request { self.error = "Impossibile caricare la wishlist. Controlla la connessione." } }
    }
}

struct LanguagePicker: View {
    @AppStorage("appLanguage") private var language = "system"
    @State private var showingLanguages = false

    private func name(for choice: String) -> Text {
        switch choice {
        case "it": Text("Italiano")
        case "en": Text("English")
        default: AppLanguage.system == "it" ? Text("Sistema · Italiano") : Text("Sistema · English")
        }
    }

    var body: some View {
        Button { showingLanguages = true } label: {
            HStack(spacing: 12) {
                Text("Lingua").foregroundStyle(inchiostro)
                Spacer()
                name(for: language).foregroundStyle(ciliegia)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(ciliegia)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("languagePicker")
        .fullScreenCover(isPresented: $showingLanguages) {
            NavigationStack {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(["system", "it", "en"], id: \.self) { choice in
                            Button {
                                language = choice
                                showingLanguages = false
                            } label: {
                                HStack {
                                    name(for: choice)
                                    Spacer()
                                    if choice == language {
                                        Image(systemName: "checkmark").foregroundStyle(ciliegia)
                                    }
                                }
                                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("language-option-\(choice)")
                            .accessibilityAddTraits(choice == language ? .isSelected : [])
                            Divider()
                        }
                    }
                    .padding(.horizontal, 24)
                }
                .background(carta.ignoresSafeArea())
                .foregroundStyle(inchiostro)
                .navigationTitle("Lingua")
                .modifier(BarraNavigazioneCarta())
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Chiudi") { showingLanguages = false }
                    }
                }
                .tint(ciliegia)
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }
}

struct ProfileView: View {
    let account: Int
    let username: String
    let avatar: String?
    let count: Int
    let wants: Int?
    let valueSession: DiscogsSession?
    let incomplete: Bool
    let loading: Bool
    let refresh: () -> Void
    let openCollection: () -> Void
    let openWishlist: () -> Void
    let switchAccount: () -> Void
    let signOut: () -> Void
    @AppStorage private var musicService: String
    @AppStorage private var collectionView: VistaCollezione
    @AppStorage("appAppearance") private var appearance = "system"
    @Environment(\.colorScheme) private var colorScheme
    @State private var showingServices = false
    @State private var showingCollectionViews = false

    init(account: Int, username: String, avatar: String?, count: Int, wants: Int?,
         valueSession: DiscogsSession? = nil, incomplete: Bool, loading: Bool,
         refresh: @escaping () -> Void, openCollection: @escaping () -> Void, openWishlist: @escaping () -> Void,
         switchAccount: @escaping () -> Void, signOut: @escaping () -> Void) {
        self.account = account; self.username = username; self.avatar = avatar; self.count = count; self.wants = wants
        self.valueSession = valueSession
        self.incomplete = incomplete; self.loading = loading; self.refresh = refresh
        self.openCollection = openCollection; self.openWishlist = openWishlist
        self.switchAccount = switchAccount; self.signOut = signOut
        _musicService = AppStorage(wrappedValue: "ask", "musicService.\(account)")
        _collectionView = AppStorage(wrappedValue: .banco, VistaCollezione.preferenceKey(account: account))
    }

    private var serviceName: LocalizedStringKey {
        switch musicService {
        case "Apple Music": "Apple Music"
        case "Spotify": "Spotify"
        default: "Chiedi ogni volta"
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Vinile A1").font(.system(.title2, design: .serif))
                Divider().padding(.top, 16)
                Text("Profilo").font(.system(.largeTitle, design: .serif)).padding(.top, 16)
                HStack(spacing: 14) {
                    AsyncImage(url: avatar.flatMap(URL.init(string:))) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Text(String(username.prefix(1)).uppercased()).font(.title2).foregroundStyle(ciliegia)
                            .frame(maxWidth: .infinity, maxHeight: .infinity).background(ciliegia.opacity(0.1))
                    }.frame(width: 60, height: 60).clipShape(Circle())
                    VStack(alignment: .leading, spacing: 4) {
                        Text("@\(username)").font(.system(.title2, design: .serif))
                        Text("Account Discogs collegato").font(.subheadline).foregroundStyle(.secondary)
                    }
                }.padding(.vertical, 28)
                Divider()
                profileRow("Collezione", value: loading || incomplete ? nil : countText(count, singular: " copia", plural: " copie"), action: openCollection)
                if let valueSession, loading || incomplete || count > 0 {
                    Divider()
                    ValoreCollezioneView(session: valueSession, sincronizzazioneInCorso: loading,
                                         url: URL(string: "https://www.discogs.com")!
                                            .appendingPathComponent("user").appendingPathComponent(username)
                                            .appendingPathComponent("collection"))
                }
                Divider()
                profileRow("Wishlist", value: wants.map { countText($0, singular: " edizione", plural: " edizioni") }, action: openWishlist)
                Text("Preferenze").font(.system(.title2, design: .serif)).padding(.top, 28).padding(.bottom, 16)
                Divider()
                Button { showingServices = true } label: {
                    HStack { Text("Servizio musicale"); Spacer(); Text(serviceName).foregroundStyle(.secondary); Image(systemName: "chevron.right").foregroundStyle(.secondary) }
                        .frame(minHeight: 52).contentShape(Rectangle())
                }.buttonStyle(.plain)
                Divider()
                profileRow("Vista collezione", value: Text(collectionView.name)) { showingCollectionViews = true }
                    .accessibilityIdentifier("collection-view-picker")
                Divider()
                Toggle("Tema scuro", isOn: Binding(
                    get: { appearance == "system" ? colorScheme == .dark : appearance == "dark" },
                    set: { appearance = $0 ? "dark" : "light" }
                )).tint(ciliegia).frame(minHeight: 52)
                Divider()
                LanguagePicker()
                Divider()
                Button(incomplete ? LocalizedStringKey("Riprendi sincronizzazione") : LocalizedStringKey("Aggiorna collezione"), action: refresh)
                    .disabled(loading).frame(minHeight: 52, alignment: .leading)
                Divider()
                Link(destination: URL(string: "https://www.discogs.com/settings/user")!) {
                    profileAction("Gestisci account su Discogs")
                }
                Divider()
                Button(action: switchAccount) { profileAction("Cambia account") }.buttonStyle(.plain)
                Divider()
                Button(action: signOut) { profileAction("Esci da questo iPhone") }.buttonStyle(.plain)
            }.padding(.horizontal, 20).padding(.vertical, 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(carta.ignoresSafeArea())
        .fullScreenCover(isPresented: $showingCollectionViews) {
            NavigationStack {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(VistaCollezione.allCases, id: \.self) { option in
                            Button {
                                collectionView = option
                                showingCollectionViews = false
                            } label: {
                                HStack(spacing: 16) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(option.name).font(.headline)
                                        Text(option.description).font(.subheadline).foregroundStyle(secondario)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    if collectionView == option {
                                        Image(systemName: "checkmark").foregroundStyle(ciliegia)
                                    }
                                }
                                .padding(.vertical, 12)
                                .frame(minHeight: 52)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(collectionView == option ? .isSelected : [])
                            .accessibilityIdentifier("collection-view-\(option.rawValue)")
                            Divider()
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                }
                .background(carta.ignoresSafeArea()).foregroundStyle(inchiostro)
                .navigationTitle("Vista collezione").navigationBarTitleDisplayMode(.inline)
                .modifier(BarraNavigazioneCarta())
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { showingCollectionViews = false } } }
            }
        }
        .fullScreenCover(isPresented: $showingServices) {
            NavigationStack {
                VStack(spacing: 0) {
                    ForEach(["ask", "Apple Music", "Spotify"], id: \.self) { service in
                        Button {
                            musicService = service
                            showingServices = false
                        } label: {
                            HStack {
                                Text(service == "ask" ? LocalizedStringKey("Chiedi ogni volta") : LocalizedStringKey(service))
                                Spacer()
                                if musicService == service { Image(systemName: "checkmark").foregroundStyle(ciliegia) }
                            }.frame(minHeight: 52).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        Divider()
                    }
                    Spacer()
                }.padding(20).background(carta.ignoresSafeArea()).foregroundStyle(inchiostro)
                    .navigationTitle("Servizio musicale").navigationBarTitleDisplayMode(.inline)
                    .modifier(BarraNavigazioneCarta())
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { showingServices = false } } }
            }.tint(ciliegia)
        }
    }

    private func countText(_ count: Int, singular: LocalizedStringKey, plural: LocalizedStringKey) -> Text {
        Text("\(count)") + Text(count == 1 ? singular : plural)
    }

    private func profileRow(_ title: LocalizedStringKey, value: Text?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack { Text(title); Spacer(); (value ?? Text("—")).foregroundStyle(.secondary); Image(systemName: "chevron.right").foregroundStyle(.secondary) }
                .frame(minHeight: 52).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private func profileAction(_ title: LocalizedStringKey) -> some View {
        HStack { Text(title).fontWeight(.medium); Spacer(); Image(systemName: "chevron.right").foregroundStyle(.secondary) }
            .frame(minHeight: 52).contentShape(Rectangle())
    }
}

private enum LetturaValore<Dato> {
    case caricamento
    case disponibile(Dato)
    case nonDisponibile
    case errore
}

@MainActor
private func aggiornaValore<Dato>(
    leggi: () async throws -> Dato,
    mostra: (LetturaValore<Dato>) -> Void
) async {
    mostra(.caricamento)
    while !Task.isCancelled {
        do {
            let dato = try await leggi()
            try Task.checkCancellation()
            mostra(.disponibile(dato))
            try await Task.sleep(for: .seconds(30 * 60))
        } catch is CancellationError {
            return
        } catch let errore as DiscogsClient.Failure {
            guard !Task.isCancelled else { return }
            if case .http(let status, _) = errore, [401, 403, 404].contains(status) {
                mostra(.nonDisponibile)
            } else {
                mostra(.errore)
            }
            return
        } catch {
            guard !Task.isCancelled else { return }
            mostra(.errore)
            return
        }
    }
}

private struct ValoreCollezioneView: View {
    let session: DiscogsSession
    let sincronizzazioneInCorso: Bool
    let url: URL

    @Environment(\.scenePhase) private var scena
    @State private var stato: LetturaValore<DiscogsClient.CollectionValue> = .caricamento
    @State private var tentativo = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Valore stimato della collezione").font(.headline)
            switch stato {
            case .caricamento:
                ProgressView("Caricamento della stima…").tint(ciliegia)
            case .disponibile(let valore) where !valore.isEmpty:
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 16) { importi(valore) }
                        .fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: 8) { importi(valore) }
                }
                Text("La stima esclude le stampe senza storico di vendita.")
                    .font(.footnote).foregroundStyle(secondario)
                fonte
            case .nonDisponibile, .disponibile:
                Text("Stima della collezione non disponibile su Discogs.")
                    .font(.subheadline).foregroundStyle(secondario)
                fonte
            case .errore:
                AvvisoValoreView(messaggio: "Impossibile caricare il valore della collezione.",
                                identificatore: "collection-value-retry") {
                    tentativo += 1
                }
            }
        }
        .padding(.vertical, 16)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("collection-value-section")
        .task(id: [scena == .active ? 1 : 0, sincronizzazioneInCorso ? 1 : 0, tentativo]) {
            guard scena == .active else { return }
            guard !sincronizzazioneInCorso else {
                stato = .caricamento
                return
            }
            await aggiornaValore(leggi: { try await session.collectionValue() }) { stato = $0 }
        }
    }

    @ViewBuilder private func importi(_ valore: DiscogsClient.CollectionValue) -> some View {
        cifra("Minimo", valore.minimum, id: "collection-value-minimum")
        cifra("Mediana", valore.median, id: "collection-value-median")
        cifra("Massimo", valore.maximum, id: "collection-value-maximum")
    }

    private func cifra(_ etichetta: LocalizedStringKey, _ valore: String?, id: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(etichetta).font(.caption).foregroundStyle(secondario)
            Text(valore ?? "—")
                .font(.subheadline.weight(.semibold)).monospacedDigit()
                .accessibilityIdentifier(id)
        }
    }

    private var fonte: some View {
        Link("Data provided by Discogs.", destination: url)
            .font(.caption).underline().foregroundStyle(secondario)
    }
}

struct ValoreEdizioneView: View {
    let releaseID: Int
    let session: DiscogsSession
    let releaseURL: URL
    var copyID: Int? = nil

    private struct Edizione: Hashable {
        let account: Int?
        let release: Int
        let copia: Int?
    }

    var body: some View {
        ValoreEdizioneContent(releaseID: releaseID, session: session, releaseURL: releaseURL)
            .id(Edizione(account: session.identity?.id, release: releaseID, copia: copyID))
    }
}

private struct ValoreEdizioneContent: View {
    let releaseID: Int
    let session: DiscogsSession
    let releaseURL: URL

    private enum Condizione: String, CaseIterable {
        case mint = "Mint (M)"
        case nearMint = "Near Mint (NM or M-)"
        case veryGoodPlus = "Very Good Plus (VG+)"
        case veryGood = "Very Good (VG)"
        case goodPlus = "Good Plus (G+)"
        case good = "Good (G)"
        case fair = "Fair (F)"
        case poor = "Poor (P)"
    }

    @Environment(\.scenePhase) private var scena
    @State private var mercato: LetturaValore<DiscogsClient.MarketplaceStats> = .caricamento
    @State private var stime: LetturaValore<[String: DiscogsClient.MarketplacePrice?]> = .caricamento
    @State private var condizione: Condizione?
    @State private var tentativoMercato = 0
    @State private var tentativoStima = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Valore della stampa").font(.headline)
            prezzoAnnunci
            menuCondizione
            if let condizione {
                stima(condizione)
                    .task(id: [scena == .active ? 1 : 0, tentativoStima]) {
                        guard scena == .active else { return }
                        await aggiornaValore(leggi: { try await session.priceSuggestions(releaseID: releaseID) }) {
                            stime = $0
                        }
                    }
            }
            Link(destination: URL(string: "https://www.discogs.com/sell/history/\(releaseID)")!) {
                Label("Storico vendite su Discogs", systemImage: "arrow.up.right")
                    .font(.subheadline).foregroundStyle(ciliegia)
                    .frame(minHeight: 44)
            }
            .accessibilityIdentifier("edition-sales-history")
            Link("Data provided by Discogs.", destination: releaseURL)
                .font(.caption).underline().foregroundStyle(secondario)
        }
        .padding(.vertical, 16)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("edition-value-section")
        .task(id: [scena == .active ? 1 : 0, tentativoMercato]) {
            guard scena == .active else { return }
            do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            await aggiornaValore(leggi: { try await session.marketplaceStats(releaseID: releaseID) }) {
                mercato = $0
            }
        }
    }

    @ViewBuilder private var prezzoAnnunci: some View {
        switch mercato {
        case .caricamento:
            ProgressView("Caricamento dei prezzi…").tint(ciliegia)
        case .disponibile(let dati):
            if dati.blocked_from_sale == true {
                Text("Vendita bloccata su Discogs.").font(.subheadline).foregroundStyle(secondario)
            } else if dati.num_for_sale == 0 || (dati.num_for_sale == nil && dati.lowest_price == nil) {
                Text("Nessun annuncio attivo su Discogs.").font(.subheadline).foregroundStyle(secondario)
                    .accessibilityIdentifier("edition-market-empty")
            } else if let prezzo = dati.lowest_price, prezzo.isUsable {
                rigaPrezzo("Annunci da", prezzo: prezzo, id: "edition-market-lowest")
            } else {
                prezziNonDisponibili
            }
        case .nonDisponibile:
            prezziNonDisponibili
        case .errore:
            AvvisoValoreView(messaggio: "Impossibile caricare i prezzi degli annunci.",
                            identificatore: "edition-market-retry") {
                tentativoMercato += 1
            }
        }
    }

    private var menuCondizione: some View {
        Menu {
            ForEach(Condizione.allCases, id: \.self) { scelta in
                Button {
                    condizione = scelta
                } label: {
                    if scelta == condizione {
                        Label(scelta.rawValue, systemImage: "checkmark")
                    } else {
                        Text(scelta.rawValue)
                    }
                }
            }
        } label: {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    Text("Condizioni del supporto").fixedSize()
                    Spacer(minLength: 4)
                    etichettaCondizione.fixedSize()
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Condizioni del supporto")
                    etichettaCondizione
                }
            }
            .font(.subheadline).frame(minHeight: 44)
            .contentShape(Rectangle())
            .foregroundStyle(ciliegia)
        }
        .accessibilityIdentifier("edition-price-condition")
    }

    private var etichettaCondizione: some View {
        HStack(spacing: 5) {
            if let condizione {
                Text(condizione.rawValue)
            } else {
                Text("Scegli per la stima")
            }
            Image(systemName: "chevron.up.chevron.down").font(.caption)
        }
    }

    @ViewBuilder private func stima(_ condizione: Condizione) -> some View {
        switch stime {
        case .caricamento:
            ProgressView("Caricamento della stima…").tint(ciliegia)
        case .disponibile(let suggerimenti):
            if let prezzo = suggerimenti[condizione.rawValue] ?? nil, prezzo.isUsable {
                rigaPrezzo("Prezzo suggerito da Discogs", prezzo: prezzo, id: "edition-suggested-price")
            } else {
                Text("Nessuna stima per queste condizioni.")
                    .font(.subheadline).foregroundStyle(secondario)
                    .accessibilityIdentifier("edition-suggestion-no-grade")
            }
        case .nonDisponibile:
            Text("Stima non disponibile per questo account Discogs.")
                .font(.subheadline).foregroundStyle(secondario)
                .accessibilityIdentifier("edition-suggestion-unavailable")
        case .errore:
            AvvisoValoreView(messaggio: "Impossibile caricare la stima per condizione.",
                            identificatore: "edition-suggestion-retry") {
                tentativoStima += 1
            }
        }
    }

    private var prezziNonDisponibili: some View {
        Text("Prezzi degli annunci non disponibili su Discogs.")
            .font(.subheadline).foregroundStyle(secondario)
            .accessibilityIdentifier("edition-market-unavailable")
    }

    private func rigaPrezzo(_ titolo: LocalizedStringKey, prezzo: DiscogsClient.MarketplacePrice, id: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(titolo).fixedSize()
                Spacer(minLength: 4)
                importo(prezzo, id: id).fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(titolo)
                importo(prezzo, id: id)
            }
        }
        .font(.subheadline)
    }

    private func importo(_ prezzo: DiscogsClient.MarketplacePrice, id: String) -> some View {
        Text(prezzo.value, format: .currency(code: prezzo.currency))
            .fontWeight(.semibold).monospacedDigit()
            .accessibilityIdentifier(id)
    }
}

private struct AvvisoValoreView: View {
    let messaggio: LocalizedStringKey
    let identificatore: String
    let riprova: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(messaggio).font(.subheadline).foregroundStyle(secondario)
            Button("Riprova", action: riprova)
                .tint(ciliegia)
                .frame(minHeight: 44, alignment: .leading)
                .accessibilityIdentifier(identificatore)
        }
    }
}

#if DEBUG
struct AccountReadRaceFixture: View {
    @StateObject private var session = DiscogsSession()
    @State private var status = "Verifica in corso"

    var body: some View {
        Text(status).task {
            await session.restore()
            guard session.identity?.id == -777 else { status = "Primo account non caricato"; return }
            let first = Task { try? await session.search("Midnight Blue") }
            guard await DiscogsRemovalFixture.waitForSearch() else { status = "Ricerca non avviata"; return }
            session.signOut()
            await session.signIn(switchingAccount: true)
            guard session.identity?.id == -778 else { status = "Secondo account non caricato"; return }
            DiscogsRemovalFixture.finishSearchWithRevocation()
            let oldResult = await first.value
            status = oldResult == nil && session.identity?.id == -778 && session.error == nil
                ? "Letture isolate" : "La vecchia risposta ha modificato la sessione"
        }
    }
}

struct AccountWriteRaceFixture: View {
    @StateObject private var session = DiscogsSession()
    @State private var status = "Verifica in corso"

    var body: some View {
        Text(status).task {
            await session.restore()
            guard session.identity?.id == -777 else { status = "Primo account non caricato"; return }
            let first = Task { await session.addWant(releaseID: 42) }
            guard await DiscogsRemovalFixture.waitForWant(username: "fixture") else { status = "Prima richiesta non avviata"; return }
            session.signOut()
            await session.signIn(switchingAccount: true)
            guard session.identity?.id == -778, !session.savingRelease else { status = "Secondo account bloccato"; return }
            let second = Task { await session.addWant(releaseID: 42) }
            guard await DiscogsRemovalFixture.waitForWant(username: "fixture_b") else { status = "Seconda richiesta non avviata"; return }
            DiscogsRemovalFixture.finishWant(username: "fixture")
            let firstResult = await first.value
            guard !firstResult, session.savingRelease else { status = "La prima risposta ha sbloccato la seconda"; return }
            let duplicate = await session.addWant(releaseID: 43)
            guard !duplicate else { status = "Scrittura concorrente consentita"; return }
            DiscogsRemovalFixture.finishWant(username: "fixture_b")
            let secondResult = await second.value
            status = secondResult && !session.savingRelease && session.identity?.id == -778
                ? "Scritture isolate" : "Seconda scrittura non completata"
        }
    }
}

/// An isolated Discogs service for exercising the real session and UI write paths.
private final class DiscogsRemovalFixture: URLProtocol {
    private static let lock = NSLock()
    private static var instances = ProcessInfo.processInfo.arguments.contains("--ui-test-add-then-remove") ? [] : [101, 102]
    private static var wanted = !ProcessInfo.processInfo.arguments.contains("--ui-test-revoked-add-want")
    private static var failedWantRemoval = false
    private static var failedIdentityOnce = false
    private static var failedSecondCollectionPage = false
    private static var failedMarketRead = false
    private static var failedCollectionValueRead = false
    private static var pendingWants: [String: DiscogsRemovalFixture] = [:]
    private static var pendingSearch: DiscogsRemovalFixture?

    private static func searchIsPending() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return pendingSearch != nil
    }

    static func waitForSearch() async -> Bool {
        for _ in 0..<100 {
            if searchIsPending() { return true }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return false
    }

    static func finishSearchWithRevocation() {
        lock.lock()
        let pending = pendingSearch
        pendingSearch = nil
        lock.unlock()
        guard let pending, let url = pending.request.url else { return }
        let response = HTTPURLResponse(url: url, statusCode: 401, httpVersion: nil, headerFields: nil)!
        pending.client?.urlProtocol(pending, didReceive: response, cacheStoragePolicy: .notAllowed)
        pending.client?.urlProtocol(pending, didLoad: Data("{}".utf8))
        pending.client?.urlProtocolDidFinishLoading(pending)
    }

    private static func hasPendingWant(username: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return pendingWants[username] != nil
    }

    static func waitForWant(username: String) async -> Bool {
        for _ in 0..<100 {
            if hasPendingWant(username: username) { return true }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return false
    }

    static func finishWant(username: String) {
        lock.lock()
        let pending = pendingWants.removeValue(forKey: username)
        lock.unlock()
        guard let pending, let url = pending.request.url else { return }
        let response = HTTPURLResponse(url: url, statusCode: 201, httpVersion: nil, headerFields: nil)!
        pending.client?.urlProtocol(pending, didReceive: response, cacheStoragePolicy: .notAllowed)
        pending.client?.urlProtocol(pending, didLoad: Data("{}".utf8))
        pending.client?.urlProtocolDidFinishLoading(pending)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        Self.lock.lock()
        let path = request.url!.path
        let method = request.httpMethod ?? "GET"
        let page = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?
            .first(where: { $0.name == "page" }).flatMap { Int($0.value ?? "") } ?? 1
        let paginated = ProcessInfo.processInfo.arguments.contains("--ui-test-profile-pages")
        let secondAccount = ProcessInfo.processInfo.arguments.contains("--ui-test-account-switch") &&
            (request.value(forHTTPHeaderField: "Authorization") ?? "").contains("oauth_token=\"fixture-b\"")
        if ProcessInfo.processInfo.arguments.contains("--ui-test-account-read-race"), method == "GET", path == "/database/search", !secondAccount {
            Self.pendingSearch = self
            Self.lock.unlock()
            return
        }
        if ProcessInfo.processInfo.arguments.contains("--ui-test-account-write-race"), method == "PUT",
           path == "/users/fixture/wants/42" || path == "/users/fixture_b/wants/42" {
            Self.pendingWants[secondAccount ? "fixture_b" : "fixture"] = self
            Self.lock.unlock()
            return
        }
        if path == "/oauth/identity", ProcessInfo.processInfo.arguments.contains("--ui-test-offline-restore"), !Self.failedIdentityOnce {
            Self.failedIdentityOnce = true
            Self.lock.unlock()
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        if ProcessInfo.processInfo.arguments.contains("--ui-test-revoked-write"), ["PUT", "POST", "DELETE"].contains(method) {
            Self.lock.unlock()
            let response = HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data("{}".utf8))
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        if method == "GET", (ProcessInfo.processInfo.arguments.contains("--ui-test-revoked-search") && path == "/database/search") ||
            (ProcessInfo.processInfo.arguments.contains("--ui-test-revoked-fields") && path == "/users/fixture/collection/fields") {
            Self.lock.unlock()
            let response = HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data("{}".utf8))
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        var status = 200
        var body: [String: Any] = [:]
        let fixtureTitle = ProcessInfo.processInfo.arguments.contains("--ui-test-long-title")
            ? "Wham! Bang! Pow! Let's Rock Out!" : "Midnight Blue"
        let info: [String: Any] = ["title": fixtureTitle, "year": 1963,
            "artists": [["name": "Kenny Burrell"]], "labels": [["name": "Blue Note", "catno": "BLP 4123"]],
            "formats": [["name": "Vinyl"]], "cover_image": ""]
        let pagination: [String: Int] = ["page": 1, "pages": 1, "items": Self.instances.count]
        switch (method, path) {
        case ("GET", "/oauth/identity"):
            if ProcessInfo.processInfo.arguments.contains("--ui-test-revoked") { status = 401 }
            else if ProcessInfo.processInfo.arguments.contains("--ui-test-account-switch") {
                body = ["id": secondAccount ? -778 : -777, "username": secondAccount ? "fixture_b" : "fixture"]
            } else { body = ["id": ProcessInfo.processInfo.arguments.contains("--ui-test-listening-links") ? -777 : 777, "username": "fixture"] }
        case ("GET", "/users/fixture") where ProcessInfo.processInfo.arguments.contains("--ui-test-account-switch"):
            if ProcessInfo.processInfo.arguments.contains("--ui-test-late-revocation") { status = 401 }
            else { body = ["id": -777, "username": "fixture"] }
        case ("GET", "/users/fixture_b"):
            body = ["id": -778, "username": "fixture_b"]
        case ("GET", "/users/fixture_b/collection/folders/0/releases"):
            body = ["pagination": ["page": 1, "pages": 1, "items": 0], "releases": []]
        case ("GET", "/users/fixture_b/wants"):
            body = ["pagination": ["page": 1, "pages": 1, "items": 0], "wants": []]
        case ("GET", "/database/search"):
            var risultati: [[String: Any]] = [[
                "id": 42, "title": "Kenny Burrell - Midnight Blue", "year": "1963",
                "format": ["Vinyl"], "catno": "BLP 4123", "cover_image": ""]]
            if ProcessInfo.processInfo.arguments.contains("--ui-test-market-other-edition") {
                risultati.append(["id": 43, "title": "Kenny Burrell - Midnight Blue", "year": "1966",
                                   "format": ["Vinyl"], "catno": "BST 84123", "cover_image": ""])
            }
            body = ["pagination": ["page": 1, "pages": 1, "items": risultati.count], "results": risultati]
        case ("GET", "/users/fixture/collection/releases/42"):
            body = ["pagination": pagination, "releases": Self.instances.map { instance in
                ["id": 42, "instance_id": instance, "folder_id": 1, "basic_information": info] as [String: Any]
            }]
        case ("POST", "/users/fixture/collection/folders/1/releases/42"):
            Self.instances.append(101); status = 201; body = ["instance_id": 101]
        case ("GET", "/users/fixture/collection/folders/0/releases"):
            let pageInstances = paginated && page == 2 ? [103] : Self.instances
            if paginated && page == 2 && !Self.failedSecondCollectionPage {
                Self.failedSecondCollectionPage = true
                status = 503
            }
            body = ["pagination": paginated ? ["page": page, "pages": 2, "items": 3] : pagination, "releases": pageInstances.map { instance in
                ["id": 42, "instance_id": instance, "folder_id": instance == 101 ? 1 : 2,
                 "date_added": "2026-11-28T12:00:00Z", "notes": [["field_id": 1, "value": instance == 101 ? "Prima copia" : "Seconda copia"]],
                 "basic_information": info] as [String: Any]
            }]
        case ("GET", "/users/fixture/collection/folders"):
            body = ["folders": [["id": 1, "name": "Casa"], ["id": 2, "name": "Studio"]]]
        case ("GET", "/users/fixture/collection/fields"):
            body = ["fields": [["id": 1, "name": "Note"]]]
        case ("GET", "/users/fixture/collection/value") where ProcessInfo.processInfo.arguments.contains("--ui-test-market-values"):
            if ProcessInfo.processInfo.arguments.contains("--ui-test-market-error"), !Self.failedCollectionValueRead {
                Self.failedCollectionValueRead = true
                status = 503
            } else {
                body = ["minimum": "€24.00", "median": "€48.00", "maximum": "€76.00"]
            }
        case ("GET", "/marketplace/stats/42") where ProcessInfo.processInfo.arguments.contains("--ui-test-market-values"):
            if ProcessInfo.processInfo.arguments.contains("--ui-test-market-error"), !Self.failedMarketRead {
                Self.failedMarketRead = true
                status = 503
            } else if ProcessInfo.processInfo.arguments.contains("--ui-test-market-no-listings") {
                body = ["lowest_price": NSNull(), "num_for_sale": NSNull(), "blocked_from_sale": false]
            } else {
                body = ["lowest_price": ["value": 24.50, "currency": "EUR"],
                        "num_for_sale": 3, "blocked_from_sale": false]
            }
        case ("GET", "/marketplace/price_suggestions/42") where ProcessInfo.processInfo.arguments.contains("--ui-test-market-values"):
            if ProcessInfo.processInfo.arguments.contains("--ui-test-market-no-suggestions") {
                status = 401
            } else {
                body = ["Near Mint (NM or M-)": ["value": 38.00, "currency": "EUR"],
                        "Very Good Plus (VG+)": ["value": 28.75, "currency": "EUR"],
                        "Very Good (VG)": NSNull()]
            }
        case ("GET", "/marketplace/stats/43") where ProcessInfo.processInfo.arguments.contains("--ui-test-market-other-edition"):
            body = ["lowest_price": ["value": 11.00, "currency": "USD"],
                    "num_for_sale": 5, "blocked_from_sale": false]
        case ("GET", "/releases/42"):
            body = ["id": 42, "title": fixtureTitle, "artists": [["name": "Kenny Burrell"]],
                    "tracklist": [["position": "A1", "title": "Chitlins Con Carne"]]]
        case ("GET", "/releases/43") where ProcessInfo.processInfo.arguments.contains("--ui-test-market-other-edition"):
            body = ["id": 43, "title": fixtureTitle, "artists": [["name": "Kenny Burrell"]], "year": 1966,
                    "formats": [["name": "Vinyl", "descriptions": ["LP", "Stereo"]]],
                    "labels": [["name": "Blue Note", "catno": "BST 84123"]],
                    "tracklist": [["position": "A1", "title": "Chitlins Con Carne"]]]
        case ("GET", "/users/fixture/wants"):
            if ProcessInfo.processInfo.arguments.contains("--ui-test-revoked-wants") { status = 401 }
            else if paginated {
                body = ["pagination": ["page": page, "pages": 2, "items": 2],
                        "wants": [["id": page == 1 ? 42 : 43, "basic_information": info]]]
            }
            else {
                body = ["pagination": ["page": 1, "pages": 1, "items": Self.wanted ? 1 : 0],
                        "wants": Self.wanted ? [["id": 42, "basic_information": info]] : []]
            }
        case ("DELETE", "/users/fixture/collection/folders/2/releases/42/instances/102"):
            Self.instances.removeAll { $0 == 102 }; status = 204
        case ("DELETE", "/users/fixture/collection/folders/1/releases/42/instances/101"):
            Self.instances.removeAll { $0 == 101 }; status = 204
        case ("DELETE", "/users/fixture/wants/42"):
            if !Self.failedWantRemoval { Self.failedWantRemoval = true; status = 503 }
            else { Self.wanted = false; status = 204 }
        default:
            status = 404
        }
        Self.lock.unlock()
        let data = status == 204 ? Data() : (try! JSONSerialization.data(withJSONObject: body))
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
}
#endif
