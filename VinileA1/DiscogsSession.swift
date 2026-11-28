import AuthenticationServices
import SwiftUI

@MainActor
final class DiscogsSession: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    @Published private(set) var identity: DiscogsClient.Identity?
    @Published private(set) var copies: [DiscogsClient.CollectionItem] = []
    @Published private(set) var loading = false
    @Published private(set) var progress: (Int, Int)?
    @Published private(set) var incomplete = false
    @Published var error: String?

    private let keychain = DiscogsKeychain()
    private var webSession: ASWebAuthenticationSession?
    private var generation = 0
    private var credentials: DiscogsCredentials?
    private var nextPage = 1

    private var oauth: DiscogsOAuth? {
        guard let key = Bundle.main.object(forInfoDictionaryKey: "DiscogsConsumerKey") as? String,
              let secret = Bundle.main.object(forInfoDictionaryKey: "DiscogsConsumerSecret") as? String,
              !key.isEmpty, !secret.isEmpty, !key.contains("$("), !secret.contains("$(") else { return nil }
        return DiscogsOAuth(consumerKey: key, consumerSecret: secret)
    }

    func restore() async {
        guard let credentials = keychain.load(), let oauth else { return }
        await connect(credentials, oauth: oauth)
    }

    func signIn() async {
        guard !loading else { return }
        guard let oauth else {
            error = "Le credenziali dell’app Discogs non sono configurate."
            return
        }
        loading = true
        error = nil
        let attempt = generation
        defer { if attempt == generation { loading = false } }
        do {
            let requestToken = try await oauth.requestToken()
            guard attempt == generation else { return }
            let callbackURL = try await authorize(url: oauth.authorizationURL(for: requestToken))
            guard attempt == generation else { return }
            let verifier = try oauth.verifier(from: callbackURL, requestToken: requestToken)
            let credentials = try await oauth.accessToken(requestToken: requestToken, verifier: verifier)
            let identity = try await DiscogsClient(oauth: oauth, credentials: credentials).identity()
            guard attempt == generation else { return }
            try keychain.save(credentials)
            self.credentials = credentials
            self.identity = identity
            await loadCollection()
        } catch {
            guard attempt == generation else { return }
            self.error = messageKey(for: error)
        }
    }

    func signOut() {
        generation += 1
        webSession?.cancel()
        keychain.remove()
        credentials = nil
        identity = nil
        copies = []
        nextPage = 1
        progress = nil
        incomplete = false
        error = nil
        loading = false
    }

    func search(_ query: String) async throws -> [DiscogsClient.SearchPage.Result] {
        guard let credentials, let oauth else { throw DiscogsClient.Failure.invalidResponse }
        return try await DiscogsClient(oauth: oauth, credentials: credentials).search(query).results
    }

    func wants() async throws -> [DiscogsClient.WantsPage.Want] {
        guard let credentials, let identity, let oauth else { throw DiscogsClient.Failure.invalidResponse }
        let client = DiscogsClient(oauth: oauth, credentials: credentials)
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

    func release(id: Int) async throws -> DiscogsClient.Release {
        guard let credentials, let oauth else { throw DiscogsClient.Failure.invalidResponse }
        return try await DiscogsClient(oauth: oauth, credentials: credentials).release(id: id)
    }

    func folderNames() async throws -> [Int: String] {
        guard let credentials, let identity, let oauth else { throw DiscogsClient.Failure.invalidResponse }
        let response = try await DiscogsClient(oauth: oauth, credentials: credentials)
            .collectionFolders(username: identity.username)
        return Dictionary(response.folders.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    }

    func fieldNames() async throws -> [Int: String] {
        guard let credentials, let identity, let oauth else { throw DiscogsClient.Failure.invalidResponse }
        let response = try await DiscogsClient(oauth: oauth, credentials: credentials)
            .collectionFields(username: identity.username)
        return Dictionary(response.fields.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    }

    func refresh() async {
        guard !loading else { return }
        loading = true
        let attempt = generation
        defer { if attempt == generation { loading = false } }
        await loadCollection()
    }

    private func connect(_ credentials: DiscogsCredentials, oauth: DiscogsOAuth) async {
        loading = true
        let attempt = generation
        defer { if attempt == generation { loading = false } }
        do {
            let identity = try await DiscogsClient(oauth: oauth, credentials: credentials).identity()
            guard attempt == generation else { return }
            self.credentials = credentials
            self.identity = identity
            await loadCollection()
        } catch let failure as DiscogsClient.Failure {
            guard attempt == generation else { return }
            if case .http(status: 401, message: _) = failure {
                keychain.remove()
            }
            error = messageKey(for: failure)
        } catch {
            guard attempt == generation else { return }
            self.error = messageKey(for: error)
        }
    }

    private func loadCollection() async {
        guard let credentials, let identity, let oauth else { return }
        let generation = self.generation
        let client = DiscogsClient(oauth: oauth, credentials: credentials)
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
            incomplete = true
            self.error = messageKey(for: error)
        }
    }

    private func messageKey(for error: Error) -> String {
        if let failure = error as? DiscogsClient.Failure { return failure.errorDescription ?? "Errore di connessione. Riprova." }
        if let failure = error as? DiscogsOAuth.CallbackError { return failure.errorDescription ?? "Errore di connessione. Riprova." }
        return "Errore di connessione. Riprova."
    }

    private func authorize(url: URL) async throws -> URL {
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
            if let identity = session.identity {
                VStack(spacing: 0) {
                    Group {
                        switch section {
                        case .collezione:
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
                                    Spacer(); ProgressView("Caricamento della collezione"); Spacer()
                                } else if session.copies.isEmpty && session.incomplete {
                                    ContentUnavailableView("Collezione non disponibile", systemImage: "wifi.exclamationmark",
                                        description: Text("Controlla la connessione e tocca Riprova."))
                                } else if session.copies.isEmpty {
                                    ContentUnavailableView("Nessun disco in collezione", systemImage: "opticaldisc",
                                        description: Text("I dischi aggiunti su Discogs compariranno qui."))
                                } else {
                                    Collezione(dischi: discs, indice: $indice).environmentObject(session)
                                }
                            }
                        case .cerca:
                            CercaDiscogs(session: session)
                        case .wishlist:
                            WishlistDiscogs(session: session)
                        case .profilo:
                            ProfileView(username: identity.username, count: session.copies.count,
                                        incomplete: session.incomplete, loading: session.loading,
                                        refresh: { Task { await session.refresh() } },
                                        signOut: { confirmSignOut = true })
                        }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                    BarraSezioni(selection: $section)
                }

            } else {
                VStack(alignment: .leading, spacing: 18) {
                    Spacer()
                    Text("Vinile A1").font(.system(.largeTitle, design: .serif))
                    Text("La tua collezione, pronta da sfogliare.")
                        .font(.title3)
                    Text("Collega Discogs per ritrovare i tuoi dischi.")
                    Button("Accedi con Discogs") {
                        Task { await session.signIn() }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(session.loading)
                    if session.loading { ProgressView("Connessione a Discogs") }
                    if let error = session.error {
                        Text(LocalizedStringKey(error)).font(.footnote).foregroundStyle(.red)
                    }
                    Spacer()
                    Link("Crea un account Discogs", destination: URL(string: "https://www.discogs.com/register")!)
                    Link("Recupera la password", destination: URL(string: "https://www.discogs.com/forgot_password")!)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
            }
        }
        .tint(ciliegia)
        .background(carta.ignoresSafeArea())
        .foregroundStyle(inchiostro)
        .task { await session.restore() }
        .confirmationDialog("Vuoi uscire da questo iPhone?", isPresented: $confirmSignOut) {
            Button("Esci", role: .destructive) { session.signOut() }
        } message: {
            Text("La tua collezione rimane su Discogs.")
        }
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

struct BarraSezioni: View {
    @Binding var selection: Sezione
    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 0) {
                ForEach(Sezione.allCases, id: \.self) { item in
                    Button { selection = item } label: {
                        VStack(spacing: 4) {
                            Image(systemName: item.icon).font(.system(size: 21))
                            Text(LocalizedStringKey(item.rawValue)).font(.caption)
                        }.frame(maxWidth: .infinity, minHeight: 58)
                    }
                    .foregroundStyle(selection == item ? ciliegia : Color.secondary)
                    .accessibilityAddTraits(selection == item ? .isSelected : [])
                }
            }
        }.padding(.horizontal, 20).background(carta)
    }
}

private struct CercaDiscogs: View {
    @ObservedObject var session: DiscogsSession
    @State private var query = ""
    @State private var results: [DiscogsClient.SearchPage.Result] = []
    @State private var loading = false
    @State private var searched = false
    @State private var error: String?
    var body: some View {
        NavigationStack {
            List {
                if loading { ProgressView("Ricerca su Discogs") }
                if let error { Text(LocalizedStringKey(error)) }
                if searched && !loading && error == nil && results.isEmpty { Text("Nessuna edizione trovata") }
                ForEach(results) { result in
                    NavigationLink {
                        DettaglioView(disco: Disco(id: result.id, instanceID: nil, title: result.title,
                            artist: "", format: (result.format ?? []).joined(separator: ", "),
                            code: result.catno ?? "", cover: result.cover_image ?? "", year: Int(result.year ?? "") ?? 0), session: session)
                    } label: {
                        VStack(alignment: .leading) {
                            Text(result.title)
                            Text([result.year ?? "", result.catno ?? "", (result.format ?? []).joined(separator: ", ")].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Cerca su Discogs")
            .searchable(text: $query, prompt: "Artista, titolo o catalogo")
            .onSubmit(of: .search) { Task { await search() } }
        }
    }
    @MainActor private func search() async {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        loading = true; error = nil; searched = true
        defer { loading = false }
        do { results = try await session.search(term) }
        catch { self.error = "Impossibile cercare su Discogs. Riprova." }
    }
}

private struct WishlistDiscogs: View {
    @ObservedObject var session: DiscogsSession
    @State private var wants: [DiscogsClient.WantsPage.Want] = []
    @State private var loading = false
    @State private var loaded = false
    @State private var error: String?
    var body: some View {
        NavigationStack {
            List {
                if loading { ProgressView("Caricamento della wishlist") }
                if let error { Text(LocalizedStringKey(error)); Button("Riprova") { Task { await load() } } }
                if loaded && wants.isEmpty && error == nil { Text("La wishlist è vuota") }
                ForEach(wants) { want in
                    let info = want.basic_information
                    NavigationLink {
                        DettaglioView(disco: Disco(id: want.id, instanceID: nil, title: info.title,
                            artist: (info.artists ?? []).map(\.name).joined(separator: ", "),
                            format: (info.formats ?? []).map(\.name).joined(separator: ", "),
                            code: (info.labels ?? []).compactMap(\.catno).joined(separator: ", "),
                            cover: info.cover_image ?? "", year: info.year ?? 0), session: session)
                    } label: {
                        VStack(alignment: .leading) {
                            Text(info.title)
                            Text((info.artists ?? []).map(\.name).joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }.navigationTitle("Wishlist").refreshable { await load() }
        }.task { if !loaded { await load() } }
    }
    @MainActor private func load() async {
        loading = true; error = nil
        defer { loading = false; loaded = true }
        do { wants = try await session.wants() }
        catch { self.error = "Impossibile caricare la wishlist. Controlla la connessione." }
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
        .sheet(isPresented: $showingLanguages) {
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
    let username: String
    let count: Int
    let incomplete: Bool
    let loading: Bool
    let refresh: () -> Void
    let signOut: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Profilo").font(.system(.largeTitle, design: .serif))
            Text("@\(username)").font(.title3)
            Text("\(count) copie in collezione")
            LanguagePicker()
            Button(incomplete ? LocalizedStringKey("Riprendi sincronizzazione") : LocalizedStringKey("Aggiorna collezione"), action: refresh)
                .disabled(loading)
            if loading { ProgressView() }
            Button("Esci", role: .destructive, action: signOut)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(24)
    }
}
