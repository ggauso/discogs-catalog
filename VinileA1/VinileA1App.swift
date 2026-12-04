import SwiftUI

struct Disco: Decodable, Identifiable {
    let id: Int
    let instanceID: Int?
    let title, artist, format, code, cover: String
    let year: Int
    var label: String? = nil
    var metadata: String {
        [label ?? (year > 0 ? String(year) : ""), format, code].filter { !$0.isEmpty }.joined(separator: " · ")
    }
    var url: URL { URL(string: "https://www.discogs.com/release/\(id)")! }
}

enum AppLanguage {
    static var system: String {
        guard let first = Locale.preferredLanguages.first,
              let code = Locale(identifier: first).language.languageCode?.identifier,
              code == "it" || code == "en" else { return "en" }
        return code
    }
}

@main
struct VinileA1App: App {
    init() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--reset-collection-view") {
            for account in [-1, -2, -777] {
                UserDefaults.standard.removeObject(forKey: VistaCollezione.preferenceKey(account: account))
            }
        }
        if ProcessInfo.processInfo.arguments.contains("--reset-language") {
            UserDefaults.standard.removeObject(forKey: "appLanguage")
        }
        if ProcessInfo.processInfo.arguments.contains("--ui-test-profile-switch") {
            UserDefaults.standard.removeObject(forKey: "musicService.-1")
            UserDefaults.standard.removeObject(forKey: "musicService.-2")
        }
        if ProcessInfo.processInfo.arguments.contains("--ui-test-listening-links") {
            UserDefaults.standard.set("https://music.apple.com/album/example", forKey: "listening.-777.42.Apple Music")
            UserDefaults.standard.set("https://open.spotify.com/album/example", forKey: "listening.-777.42.Spotify")
            UserDefaults.standard.removeObject(forKey: "musicService.-777")
        }
        if ProcessInfo.processInfo.arguments.contains("--ui-test-account-switch") {
            UserDefaults.standard.set("https://open.spotify.com/playlist/fixture-a", forKey: "listening.-777.42.Spotify")
            UserDefaults.standard.removeObject(forKey: "listening.-778.42.Spotify")
            UserDefaults.standard.removeObject(forKey: "musicService.-777")
            UserDefaults.standard.removeObject(forKey: "musicService.-778")
            UserDefaults.standard.removeObject(forKey: "search.recent.-777")
            UserDefaults.standard.removeObject(forKey: "search.recent.-778")
        }
        if ProcessInfo.processInfo.arguments.contains("--ui-test-reset-copy-timeout") {
            UserDefaults.standard.removeObject(forKey: "collection.pending.-1.102")
            UserDefaults.standard.removeObject(forKey: "collection.added.-1.102")
        }
        #endif
    }

    @AppStorage("appLanguage") private var language = "system"
    @AppStorage("appAppearance") private var appearance = "system"

    private var locale: Locale {
        if language == "it" || language == "en" { return Locale(identifier: language) }
        return Locale(identifier: AppLanguage.system)
    }

    var body: some Scene {
        WindowGroup {
            Group {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ui-test-keychain") {
                KeychainFixture()
            } else if ProcessInfo.processInfo.arguments.contains("--ui-test-account-write-race") {
                AccountWriteRaceFixture()
            } else if ProcessInfo.processInfo.arguments.contains("--ui-test-account-read-race") {
                AccountReadRaceFixture()
            } else if ProcessInfo.processInfo.arguments.contains("--ui-test-splash") {
                SplashVinile().background(carta.ignoresSafeArea()).foregroundStyle(inchiostro)
            } else if ProcessInfo.processInfo.arguments.contains("--ui-test-login") {
                AccessoDiscogsView(loading: false, error: nil, signIn: {},
                                   loadSamples: ProcessInfo.processInfo.arguments.contains("--ui-test-live-covers"))
                    .background(carta.ignoresSafeArea())
                    .foregroundStyle(inchiostro)
                    .tint(ciliegia)
            } else if ProcessInfo.processInfo.arguments.contains("--ui-test-banco") {
                let url = Bundle.main.url(forResource: "Catalogo", withExtension: "json")
                let data = url.flatMap { try? Data(contentsOf: $0) }
                let discs = data.flatMap { try? JSONDecoder().decode([Disco].self, from: $0) } ?? []
                BancoFixture(dischi: discs)
            } else {
                DiscogsRoot()
            }
            #else
            DiscogsRoot()
            #endif
            }
            .environment(\.locale, locale)
            .preferredColorScheme(appearance == "dark" ? .dark : appearance == "light" ? .light : nil)
        }
    }
}

#if DEBUG
private struct KeychainFixture: View {
    @State private var result = "Checking keychain"

    var body: some View {
        Text(result).task {
            let keychain = DiscogsKeychain(service: "it.vinilea1.test.\(UUID().uuidString)")
            let credentials = DiscogsCredentials(token: "test-token", secret: "test-secret")
            defer { try? keychain.remove() }
            do {
                try keychain.save(credentials)
                if let stored = try keychain.load(), stored.token == credentials.token, stored.secret == credentials.secret {
                    result = "Keychain round-trip succeeded"
                } else {
                    result = "Keychain round-trip failed"
                }
            } catch {
                result = "Keychain round-trip failed"
            }
        }
    }
}

private struct BancoFixture: View {
    let dischi: [Disco]
    @State private var section: Sezione = .collezione
    @State private var indice = 0
    @State private var profileAccount = -1
    @StateObject private var session = DiscogsSession()
    var body: some View {
        TabView(selection: $section) {
            Collezione(dischi: dischi, indice: $indice, account: profileAccount).environmentObject(session)
                .modifier(VisibilitaBarraSistema())
                .tabItem { Label("Collezione", systemImage: Sezione.collezione.icon) }.tag(Sezione.collezione)
            CercaDiscogs(session: session).modifier(VisibilitaBarraSistema()).tabItem { Label("Cerca", systemImage: Sezione.cerca.icon) }.tag(Sezione.cerca)
            WishlistDiscogs(session: session).modifier(VisibilitaBarraSistema()).tabItem { Label("Wishlist", systemImage: Sezione.wishlist.icon) }.tag(Sezione.wishlist)
            ProfileView(account: profileAccount, username: profileAccount == -1 ? "solco_77" : "lato_b", avatar: nil,
                        count: profileAccount == -1 ? dischi.count : 0, wants: profileAccount == -1 ? 4 : 0,
                        incomplete: false, loading: false, refresh: {},
                        openCollection: { section = .collezione }, openWishlist: { section = .wishlist },
                        switchAccount: {
                            if ProcessInfo.processInfo.arguments.contains("--ui-test-profile-switch") {
                                profileAccount = profileAccount == -1 ? -2 : -1
                            }
                        }, signOut: {})
                .id(profileAccount)
                .modifier(VisibilitaBarraSistema())
                .tabItem { Label("Profilo", systemImage: Sezione.profilo.icon) }.tag(Sezione.profilo)
        }.background(carta).tint(ciliegia)
            .modifier(NavigazioneAdattiva(selection: $section))
    }
}
#endif

let larghezzaNavigazioneLaterale: CGFloat = 78
func larghezzaMetaDuo(_ geometry: GeometryProxy, centro: CGFloat?) -> CGFloat {
    guard let centro else { return (geometry.size.width + larghezzaNavigazioneLaterale) / 2 }
    return centro - geometry.frame(in: .global).minX
}

struct LineaPannelloDuo: View {
    var body: some View {
        Color(red: 0.8039, green: 0.7529, blue: 0.6863)
            .frame(width: 1)
            .padding(.vertical, 28)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct BordoPannelloDuo: ViewModifier {
    func body(content: Content) -> some View {
        content.overlay(alignment: .trailing) { LineaPannelloDuo() }
    }
}

func coloreTema(chiaro: UIColor, scuro: UIColor) -> Color {
    Color(uiColor: UIColor { traits in traits.userInterfaceStyle == .dark ? scuro : chiaro })
}
let carta = coloreTema(chiaro: UIColor(red: 0.965, green: 0.941, blue: 0.902, alpha: 1), scuro: UIColor(red: 0.14, green: 0.125, blue: 0.115, alpha: 1))
let inchiostro = coloreTema(chiaro: UIColor(red: 0.19, green: 0.15, blue: 0.13, alpha: 1), scuro: UIColor(red: 0.96, green: 0.92, blue: 0.86, alpha: 1))
let secondario = coloreTema(chiaro: UIColor(red: 0.40, green: 0.35, blue: 0.31, alpha: 1), scuro: UIColor(red: 0.77, green: 0.71, blue: 0.65, alpha: 1))
let ciliegia = coloreTema(chiaro: UIColor(red: 0.51, green: 0.20, blue: 0.17, alpha: 1), scuro: UIColor(red: 1, green: 0.62, blue: 0.56, alpha: 1))
let smalto = Color(red: 0.51, green: 0.20, blue: 0.17)
let selezioneTema = coloreTema(chiaro: UIColor(red: 0.9176, green: 0.8784, blue: 0.8196, alpha: 1), scuro: UIColor(red: 0.29, green: 0.25, blue: 0.23, alpha: 1))
private enum Pannello: String, Identifiable {
    case ricerca, dettaglio, recenti
    var id: Self { self }
}

struct Collezione: View {
    let dischi: [Disco]
    @EnvironmentObject private var session: DiscogsSession
    @Binding var indice: Int
    @AppStorage private var vista: VistaCollezione
    @State private var discoSulPiatto: Int?
    @State private var pannello: Pannello?
    @State private var query = ""
    @State private var showingNotes = false
    @State private var columnVisibility = NavigationSplitViewVisibility.all
    @Environment(\.accessibilityReduceMotion) private var riduci
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.navigazioneLaterale) private var navigazioneLaterale
    @Environment(\.centroDisplayDuo) private var centroDisplayDuo
    @ScaledMetric private var margine: CGFloat = 20

    init(dischi: [Disco], indice: Binding<Int>, account: Int) {
        self.dischi = dischi
        _indice = indice
        _vista = AppStorage(wrappedValue: .banco, VistaCollezione.preferenceKey(account: account))
    }

    private var titolo: LocalizedStringKey {
        vista == .banco ? "Jukebox" : vista.name
    }

    private var dettaglioSelezionato: some View {
        let selected = dischi[min(indice, dischi.count - 1)]
        return NavigationStack {
            DettaglioView(disco: selected, session: session, inPannello: true)
        }
        .id(selected.instanceID ?? selected.id)
    }

    private func scegli(_ posizione: Int) {
        discoSulPiatto = nil
        indice = (posizione + dischi.count) % dischi.count
    }

    var body: some View {
        Group {
            if sizeClass == .regular && navigazioneLaterale && !dischi.isEmpty {
                GeometryReader { geometry in
                    // The right navigation rail occupies part of the right physical half.
                    let leftWidth = larghezzaMetaDuo(geometry, centro: centroDisplayDuo)
                    HStack(spacing: 0) {
                        bancoContent
                            .frame(width: leftWidth)
                            .background(carta)
                            .modifier(BordoPannelloDuo())
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier("duo-banco-panel")
                        Group {
                            if showingNotes {
                                NavigationStack {
                                    NoteCopiaView(disco: dischi[min(indice, dischi.count - 1)], session: session, mostraRitorno: false)
                                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { showingNotes = false } } }
                                }
                                .accessibilityIdentifier("copy-notes-panel")
                            } else {
                                dettaglioSelezionato
                            }
                        }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier("duo-detail-panel")
                    }
                }
            } else if sizeClass == .regular && !dischi.isEmpty {
                GeometryReader { geometry in
                    NavigationSplitView(columnVisibility: $columnVisibility) {
                        bancoContent
                            .background(carta)
                            .overlay(alignment: .trailing) {
                                if navigazioneLaterale {
                                    Color(red: 0.8039, green: 0.7529, blue: 0.6863)
                                        .frame(width: 1)
                                        .padding(.vertical, 28)
                                }
                            }
                            .navigationSplitViewColumnWidth(
                                min: 280,
                                ideal: navigazioneLaterale ? larghezzaMetaDuo(geometry, centro: centroDisplayDuo) : 350,
                                max: navigazioneLaterale ? 600 : 440
                            )
                    } detail: {
                        dettaglioSelezionato
                    }
                    .navigationSplitViewStyle(.balanced)
                }
            } else {
                bancoContent
            }
        }
        .onChange(of: vista) { _, _ in discoSulPiatto = nil }
        .onChange(of: dischi.map { $0.instanceID ?? $0.id }) { previous, current in
            guard !current.isEmpty else {
                indice = 0
                return
            }
            if previous.indices.contains(indice),
               let newIndex = current.firstIndex(of: previous[indice]) {
                indice = newIndex
            } else {
                indice = min(indice, current.count - 1)
            }
        }
        .background(carta.ignoresSafeArea()).foregroundStyle(inchiostro)
        .tint(ciliegia)
        .fullScreenCover(isPresented: Binding(
            get: { showingNotes && !(sizeClass == .regular && navigazioneLaterale) },
            set: { showingNotes = $0 }
        )) {
            if !dischi.isEmpty {
                NavigationStack {
                    NoteCopiaView(disco: dischi[min(indice, dischi.count - 1)], session: session, mostraRitorno: false)
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { showingNotes = false } } }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("copy-notes-screen")
            }
        }
        .fullScreenCover(item: $pannello) { panel in
            NavigationStack {
                Group {
                if panel == .ricerca {
                    List(dischi.indices.filter { i in
                        let row = dischi[i]
                        return query.split(whereSeparator: \.isWhitespace).allSatisfy {
                            (row.artist + " " + row.title + " " + row.code).localizedStandardContains(String($0))
                        }
                    }, id: \.self) { i in
                        Button {
                            scegli(i); pannello = nil
                        } label: {
                            RigaDiscoCollezione(disco: dischi[i])
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("collection-copy-\(dischi[i].instanceID ?? dischi[i].id)")
                        .listRowBackground(carta)
                    }.searchable(text: $query, prompt: "Artista, titolo o catalogo")
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .background(carta)
                    .navigationTitle("Tutta la collezione")
                    .modifier(BarraNavigazioneCarta())
                } else if panel == .recenti {
                    let dates = Dictionary(session.copies.compactMap { copy in
                        copy.date_added.map { (copy.instance_id, $0) }
                    }, uniquingKeysWith: { first, _ in first })
                    let indices = dischi.indices.filter { dischi[$0].instanceID.flatMap { dates[$0] } != nil }
                        .sorted { (dates[dischi[$0].instanceID!] ?? "") > (dates[dischi[$1].instanceID!] ?? "") }
                    List(indices, id: \.self) { i in
                        Button {
                            scegli(i); pannello = nil
                        } label: {
                            RigaDiscoCollezione(disco: dischi[i])
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("collection-copy-\(dischi[i].instanceID ?? dischi[i].id)")
                        .listRowBackground(carta)
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .background(carta)
                    .navigationTitle("Ultimi dischi aggiunti")
                    .modifier(BarraNavigazioneCarta())
                } else if !dischi.isEmpty {
                    let row = dischi[min(indice, dischi.count - 1)]
                    DettaglioView(disco: row, session: session)
                }
                }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            pannello = nil
                        } label: {
                            Label(panel == .dettaglio ? LocalizedStringKey("Alla collezione") : LocalizedStringKey("Chiudi"),
                                  systemImage: "chevron.left")
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var azioniCollezione: some View {
        Button { query = ""; pannello = .ricerca } label: {
            Label("Tutti i dischi", systemImage: "list.bullet")
                .fixedSize(horizontal: true, vertical: false)
                .frame(maxWidth: .infinity)
        }
        .accessibilityLabel(Text("Mostra tutti i dischi"))
        .buttonStyle(ComandoCollezioneStyle())
        if session.copies.contains(where: { $0.date_added != nil }) {
            Button { pannello = .recenti } label: {
                Label("Recenti", systemImage: "clock")
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(maxWidth: .infinity)
            }
            .accessibilityLabel(Text("Ultimi dischi aggiunti"))
            .buttonStyle(ComandoCollezioneStyle())
        }
    }

    private var bancoContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if sizeClass == .regular {
                    HStack(alignment: .firstTextBaseline) {
                        Text(titolo).font(.system(.largeTitle, design: .serif))
                    }
                } else {
                    HStack {
                        Text("Vinile A1").font(.system(.title2, design: .serif))
                        Spacer()
                        Button { query = ""; pannello = .ricerca } label: {
                            Label("Cerca", systemImage: "magnifyingglass").frame(minHeight: 44)
                        }
                    }
                    Divider()
                    Text(titolo).font(.system(.largeTitle, design: .serif))
                        .padding(.top, 16)
                }
                HStack {
                    Text("Tutta la collezione")
                    Spacer()
                    if dischi.count == 1 { Text("1 copia").monospacedDigit() }
                    else { Text("\(dischi.count) copie").monospacedDigit() }
                }.font(.subheadline).foregroundStyle(secondario)
                if !dischi.isEmpty {
                    let current = min(indice, dischi.count - 1)
                    let disco = dischi[current]
                    let chiaveCopia = disco.instanceID ?? disco.id
                    let sulPiatto = vista == .scaffale && discoSulPiatto == chiaveCopia
                    Group {
                        if sulPiatto {
                            GiradischiView(disco: disco, riduci: riduci)
                                .aspectRatio(1.48, contentMode: .fit)
                                .accessibilityLabel("Giradischi")
                                .accessibilityIdentifier("turntable")
                        } else if vista == .scaffale {
                            ScaffaleView(dischi: dischi, indice: current, scegli: scegli) { discoSulPiatto = chiaveCopia }
                        } else {
                            BancoView(disco: disco, seguente: dischi[(current + 1) % dischi.count],
                                      posizione: indice % 4, caricato: false, riduci: riduci,
                                      sfoglia: { scegli(indice + $0) },
                                      tasto: { slot in
                                          let i = indice / 4 * 4 + slot
                                          if i < dischi.count { scegli(i) }
                                      }, dettagli: { pannello = .dettaglio }, sulPiatto: {}, modello: vista)
                                .id(vista)
                                .aspectRatio(1.30, contentMode: .fit)
                                .accessibilityHidden(true)
                        }
                    }
                    .padding(.vertical, 8)
                    Divider()
                    HStack(alignment: .top, spacing: 20) {
                        if vista == .scaffale {
                            Text("\(current + 1) / \(dischi.count)")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(secondario)
                                .padding(.top, 8)
                                .accessibilityLabel("Copia \(current + 1) di \(dischi.count)")
                                .accessibilityIdentifier("shelf-position")
                        } else {
                            Text("A\(indice % 4 + 1)")
                                .font(.system(.title3, design: .monospaced))
                                .foregroundStyle(ciliegia)
                                .frame(width: 38, alignment: .leading)
                                .padding(.top, 8)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Button { pannello = .dettaglio } label: {
                                Text(disco.title).font(.system(.largeTitle, design: .serif))
                                    .multilineTextAlignment(.leading)
                            }.accessibilityHint("Apre i dettagli dell’edizione")
                            Text(disco.artist).font(.title3)
                            Text(disco.metadata).font(.footnote).foregroundStyle(secondario).padding(.top, 4)
                        }
                    }.padding(.top, 12)
                    if sulPiatto {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) { azioniGiradischi(disco) }
                            VStack(spacing: 8) { azioniGiradischi(disco) }
                        }
                        .padding(.top, 16)
                    } else {
                        HStack(spacing: 8) {
                            Button { scegli(indice - 1) } label: { freccia("chevron.left") }
                                .accessibilityLabel("Copertina precedente")
                            if vista == .scaffale {
                                azionePrimaria("Metti sul piatto") { discoSulPiatto = chiaveCopia }
                            } else {
                                azioneEdizione(disco)
                            }
                            Button { scegli(indice + 1) } label: { freccia("chevron.right") }
                                .accessibilityLabel("Copertina successiva")
                        }
                        .padding(.top, 16)
                    }
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { azioniCollezione }
                        VStack(alignment: .leading, spacing: 8) { azioniCollezione }
                    }
                    .padding(.top, 16)
                    HStack {
                        Link("Data provided by Discogs.", destination: disco.url)
                            .underline().font(.footnote).foregroundStyle(secondario)
                        Spacer(minLength: 8)
                        Button("Pesca un disco") {
                            if dischi.count > 1 { scegli(indice + Int.random(in: 1..<dischi.count)) }
                        }.foregroundStyle(ciliegia).font(.subheadline).frame(minHeight: 44)
                    }.padding(.top, 8)

                } else {
                    ContentUnavailableView("Catalogo non disponibile", systemImage: "opticaldisc")
                }
            }.padding(.horizontal, min(margine, 28))
                .padding(.top, navigazioneLaterale && sizeClass == .regular ? 24 : 0)
                .padding(.bottom, 24)
        }
    }

    @ViewBuilder private func azioneEdizione(_ disco: Disco) -> some View {
        if sizeClass == .regular && disco.instanceID != nil {
            Button("Note della copia") { showingNotes = true }
                .font(.headline).foregroundStyle(ciliegia)
                .frame(maxWidth: .infinity, minHeight: 50)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(ciliegia.opacity(0.35)))
        } else {
            azionePrimaria("Apri edizione") { pannello = .dettaglio }
        }
    }

    private func azionePrimaria(_ titolo: LocalizedStringKey, azione: @escaping () -> Void) -> some View {
        Button(action: azione) {
            Text(titolo)
                .font(.headline).foregroundStyle(.white)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(smalto, in: RoundedRectangle(cornerRadius: 6))
        }
    }

    @ViewBuilder private func azioniGiradischi(_ disco: Disco) -> some View {
        Button { discoSulPiatto = nil } label: {
            Label("Torna allo scaffale", systemImage: "chevron.left")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(ComandoCollezioneStyle())
        if !(sizeClass == .regular && navigazioneLaterale && disco.instanceID == nil) {
            azioneEdizione(disco)
        }
    }

    private func freccia(_ nome: String) -> some View {
        Image(systemName: nome).frame(width: 44, height: 44)
    }

}


struct BarraNavigazioneCarta: ViewModifier {
    func body(content: Content) -> some View {
        content
            .toolbarBackground(carta, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
    }
}

private struct ComandoCollezioneStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.medium))
            .foregroundStyle(inchiostro)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(configuration.isPressed ? inchiostro.opacity(0.06) : .clear,
                        in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(red: 0.80, green: 0.75, blue: 0.69)))
    }
}

private struct RigaDiscoCollezione: View {
    let disco: Disco
    var body: some View {
        HStack(spacing: 12) {
            MiniaturaCopertina(url: disco.cover)
            VStack(alignment: .leading, spacing: 4) {
                Text(disco.title).font(.body)
                Text(disco.artist).font(.caption).foregroundStyle(.secondary)
                if !disco.metadata.isEmpty {
                    Text(disco.metadata).font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary).accessibilityHidden(true)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

struct MiniaturaCopertina: View {
    let url: String
    var body: some View {
        AsyncImage(url: URL(string: url)) { phase in
            if let image = phase.image { image.resizable().scaledToFill() }
            else { Rectangle().fill(Color.secondary.opacity(0.12)).overlay(Image(systemName: "opticaldisc").foregroundStyle(.secondary)) }
        }
        .frame(width: 56, height: 56).clipped().accessibilityHidden(true)
    }
}

struct DiscoCaricamento: View {
    let dimensione: CGFloat
    @Environment(\.accessibilityReduceMotion) private var riduci
    @State private var rotating = false

    var body: some View {
        Image(systemName: "opticaldisc")
            .font(.system(size: dimensione))
            .foregroundStyle(ciliegia)
            .rotationEffect(.degrees(rotating && !riduci ? 360 : 0))
            .animation(riduci ? nil : .linear(duration: 2).repeatForever(autoreverses: false), value: rotating)
            .accessibilityHidden(true)
            .onAppear { rotating = true }
    }
}

struct CaricamentoVinile: View {
    let titolo: LocalizedStringKey
    var body: some View {
        HStack(spacing: 12) {
            DiscoCaricamento(dimensione: 24)
            Text(titolo).font(.subheadline)
        }
        .accessibilityElement(children: .combine)
    }
}

struct SplashVinile: View {
    var body: some View {
        DiscoCaricamento(dimensione: 72)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Ripristino della sessione"))
    }
}
