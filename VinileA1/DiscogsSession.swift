import AuthenticationServices
import OSLog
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
    private let loginLog = Logger(subsystem: "it.vinilea1.banco", category: "DiscogsLogin")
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
        var stage = "request_token"
        defer { if attempt == generation { loading = false } }
        do {
            let requestToken = try await oauth.requestToken()
            guard attempt == generation else { return }
            stage = "authorization"
            let callbackURL = try await authorize(url: oauth.authorizationURL(for: requestToken))
            guard attempt == generation else { return }
            stage = "callback_validation"
            let verifier = try oauth.verifier(from: callbackURL, requestToken: requestToken)
            stage = "access_token"
            let credentials = try await oauth.accessToken(requestToken: requestToken, verifier: verifier)
            stage = "identity"
            let identity = try await DiscogsClient(oauth: oauth, credentials: credentials).identity()
            guard attempt == generation else { return }
            stage = "keychain"
            try keychain.save(credentials)
            self.credentials = credentials
            self.identity = identity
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
        if DiscogsOAuth.isCancelled(error) { return DiscogsOAuth.cancelledMessage }
        if (error as NSError).domain == NSOSStatusErrorDomain {
            return "Impossibile salvare l’accesso su questo iPhone. Riprova."
        }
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
                    .modifier(VisibilitaBarraSistema())
                    .tabItem { Label("Collezione", systemImage: Sezione.collezione.icon) }.tag(Sezione.collezione)
                    CercaDiscogs(session: session)
                        .modifier(VisibilitaBarraSistema())
                        .tabItem { Label("Cerca", systemImage: Sezione.cerca.icon) }.tag(Sezione.cerca)
                    WishlistDiscogs(session: session)
                        .modifier(VisibilitaBarraSistema())
                        .tabItem { Label("Wishlist", systemImage: Sezione.wishlist.icon) }.tag(Sezione.wishlist)
                    ProfileView(username: identity.username, count: session.copies.count,
                                incomplete: session.incomplete, loading: session.loading,
                                refresh: { Task { await session.refresh() } },
                                signOut: { confirmSignOut = true })
                        .modifier(VisibilitaBarraSistema())
                        .tabItem { Label("Profilo", systemImage: Sezione.profilo.icon) }.tag(Sezione.profilo)
                }
                .modifier(NavigazioneAdattiva(selection: $section))

            } else {
                AccessoDiscogsView(loading: session.loading, error: session.error) {
                    Task { await session.signIn() }
                }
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

struct AccessoDiscogsView: View {
    let loading: Bool
    let error: String?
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
                        Text(error == DiscogsOAuth.cancelledMessage
                             ? LocalizedStringKey("Riprova con Discogs") : LocalizedStringKey("Accedi con Discogs"))
                            .font(.custom("HelveticaNeue-Medium", size: 17, relativeTo: .body))
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .foregroundStyle(.white)
                    .background(ciliegia, in: RoundedRectangle(cornerRadius: 6))
                    .disabled(loading)
                    .opacity(loading ? 0.7 : 1)
                    if loading {
                        ProgressView("Connessione a Discogs").padding(.top, 10)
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
        .sheet(item: $selectedDetail) { disc in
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

private extension EnvironmentValues {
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
    @Binding var selection: Sezione

    func body(content: Content) -> some View {
        GeometryReader { geometry in
            let fullWidth = geometry.size.width + geometry.safeAreaInsets.leading + geometry.safeAreaInsets.trailing
            let sideNavigation = fullWidth >= 430 && geometry.size.height < 750
            if sideNavigation {
                HStack(spacing: 0) {
                    content
                        .environment(\.navigazioneLaterale, true)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    BarraLaterale(selection: $selection)
                        .ignoresSafeArea(.container, edges: barraSulBordoDestro ? .bottom : [])
                }
                .ignoresSafeArea(.container, edges: barraSulBordoDestro ? .trailing : [])
            } else {
                content.environment(\.navigazioneLaterale, false)
            }
        }
    }
}

private struct BarraLaterale: View {
    @Binding var selection: Sezione
    private let panel = Color(red: 1, green: 0.9765, blue: 0.9373)
    private let separator = Color(red: 0.8039, green: 0.7529, blue: 0.6863)
    private let selected = Color(red: 0.9176, green: 0.8784, blue: 0.8196)
    private let secondary = Color(red: 0.4039, green: 0.3529, blue: 0.3137)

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
        .frame(width: 78)
        .frame(maxHeight: .infinity)
        .background(panel.ignoresSafeArea(edges: [.top, .bottom, .trailing]))
        .overlay(alignment: .leading) { separator.frame(width: 1).ignoresSafeArea(edges: [.top, .bottom]) }
    }
}

struct CercaDiscogs: View {
    @ObservedObject var session: DiscogsSession
    @State private var query = ""
    @State private var results: [DiscogsClient.SearchPage.Result] = []
    @State private var selected: Int?
    @State private var loading = false
    @State private var searched = false
    @State private var error: String?

    var body: some View {
        NavigationSplitView {
            List(selection: $selected) {
                if loading { ProgressView("Ricerca su Discogs") }
                if let error { Text(LocalizedStringKey(error)) }
                if searched && !loading && error == nil && results.isEmpty { Text("Nessuna edizione trovata") }
                ForEach(results) { result in
                    NavigationLink(value: result.id) {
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
            .navigationSplitViewColumnWidth(min: 320, ideal: 440, max: 500)
        } detail: {
            if let result = results.first(where: { $0.id == selected }) {
                DettaglioView(disco: Disco(id: result.id, instanceID: nil, title: result.title,
                    artist: "", format: (result.format ?? []).joined(separator: ", "),
                    code: result.catno ?? "", cover: result.cover_image ?? "", year: Int(result.year ?? "") ?? 0), session: session)
            } else {
                ContentUnavailableView("Seleziona un’edizione", systemImage: "opticaldisc")
            }
        }
        .navigationSplitViewStyle(.balanced)
    }

    @MainActor private func search() async {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        loading = true; error = nil; searched = true
        defer { loading = false }
        do {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ui-test-banco"),
               let url = Bundle.main.url(forResource: "Catalogo", withExtension: "json"),
               let data = try? Data(contentsOf: url),
               let discs = try? JSONDecoder().decode([Disco].self, from: data) {
                results = discs.filter { ($0.title + " " + $0.artist + " " + $0.code).localizedStandardContains(term) }
                    .map { DiscogsClient.SearchPage.Result(id: $0.id, title: $0.title, master_id: nil,
                        year: String($0.year), format: [$0.format], catno: $0.code, cover_image: $0.cover) }
                selected = nil
                return
            }
            #endif
            let found = try await session.search(term)
            results = found
            if !found.contains(where: { $0.id == selected }) { selected = nil }
        } catch { self.error = "Impossibile cercare su Discogs. Riprova." }
    }
}

struct WishlistDiscogs: View {
    @ObservedObject var session: DiscogsSession
    @State private var wants: [DiscogsClient.WantsPage.Want] = []
    @State private var selected: Int?
    @State private var loading = false
    @State private var loaded = false
    @State private var error: String?

    var body: some View {
        NavigationSplitView {
            List(selection: $selected) {
                if loading { ProgressView("Caricamento della wishlist") }
                if let error { Text(LocalizedStringKey(error)); Button("Riprova") { Task { await load() } } }
                if loaded && wants.isEmpty && error == nil { Text("La wishlist è vuota") }
                ForEach(wants) { want in
                    let info = want.basic_information
                    NavigationLink(value: want.id) {
                        VStack(alignment: .leading) {
                            Text(info.title)
                            Text((info.artists ?? []).map(\.name).joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Wishlist").refreshable { await load() }
            .navigationSplitViewColumnWidth(min: 320, ideal: 440, max: 500)
        } detail: {
            if let want = wants.first(where: { $0.id == selected }) {
                let info = want.basic_information
                DettaglioView(disco: Disco(id: want.id, instanceID: nil, title: info.title,
                    artist: (info.artists ?? []).map(\.name).joined(separator: ", "),
                    format: (info.formats ?? []).map(\.name).joined(separator: ", "),
                    code: (info.labels ?? []).compactMap(\.catno).joined(separator: ", "),
                    cover: info.cover_image ?? "", year: info.year ?? 0), session: session)
            } else {
                ContentUnavailableView("Seleziona un’edizione", systemImage: "opticaldisc")
            }
        }
        .navigationSplitViewStyle(.balanced)
        .task { if !loaded { await load() } }
    }
    @MainActor private func load() async {
        loading = true; error = nil
        defer { loading = false; loaded = true }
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
            wants = found
            if !found.contains(where: { $0.id == selected }) { selected = nil }
        } catch { self.error = "Impossibile caricare la wishlist. Controlla la connessione." }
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
