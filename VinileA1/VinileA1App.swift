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
        if ProcessInfo.processInfo.arguments.contains("--reset-language") {
            UserDefaults.standard.removeObject(forKey: "appLanguage")
        }
        #endif
    }

    @AppStorage("appLanguage") private var language = "system"

    private var locale: Locale {
        if language == "it" || language == "en" { return Locale(identifier: language) }
        return Locale(identifier: AppLanguage.system)
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ui-test-banco") {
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
        }.environment(\.locale, locale)
    }
}

#if DEBUG
private struct BancoFixture: View {
    let dischi: [Disco]
    @State private var section: Sezione = .collezione
    @State private var indice = 0
    @StateObject private var session = DiscogsSession()
    var body: some View {
        VStack(spacing: 0) {
            if section == .profilo {
                ProfileView(username: "solco_77", count: dischi.count, incomplete: false, loading: false, refresh: {}, signOut: {})
            }
            else { Collezione(dischi: dischi, indice: $indice).environmentObject(session) }
            BarraSezioni(selection: $section)
        }.background(carta)
    }
}
#endif

let carta = Color(red: 0.965, green: 0.941, blue: 0.902)
let inchiostro = Color(red: 0.19, green: 0.15, blue: 0.13)
private let secondario = Color(red: 0.40, green: 0.35, blue: 0.31)
let ciliegia = Color(red: 0.51, green: 0.20, blue: 0.17)
private enum Pannello: String, Identifiable {
    case ricerca, dettaglio
    var id: Self { self }
}

struct Collezione: View {
    let dischi: [Disco]
    @EnvironmentObject private var session: DiscogsSession
    @Binding var indice: Int
    @State private var pannello: Pannello?
    @State private var query = ""
    @Environment(\.accessibilityReduceMotion) private var riduci
    @ScaledMetric private var margine: CGFloat = 20

    private func scegli(_ posizione: Int) {
        indice = (posizione + dischi.count) % dischi.count
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Vinile A1").font(.system(.title2, design: .serif))
                    Spacer()
                    Button { query = ""; pannello = .ricerca } label: {
                        Label("Cerca", systemImage: "magnifyingglass").frame(minHeight: 44)
                    }
                }
                Divider()
                Text("Jukebox").font(.system(size: 42, weight: .medium, design: .serif))
                    .padding(.top, 16)
                HStack {
                    Text("Tutta la collezione")
                    Spacer()
                    Text("\(dischi.count) copie").monospacedDigit()
                }.font(.subheadline).foregroundStyle(secondario)
                if !dischi.isEmpty {
                    let current = min(indice, dischi.count - 1)
                    let disco = dischi[current]
                    BancoView(disco: disco, seguente: dischi[(current + 1) % dischi.count],
                              posizione: indice % 4, caricato: false, riduci: riduci,
                              sfoglia: { scegli(indice + $0) },
                              tasto: { slot in
                                  let i = indice / 4 * 4 + slot
                                  if i < dischi.count { scegli(i) }
                              }, dettagli: { pannello = .dettaglio }, sulPiatto: {})
                        .aspectRatio(1.19, contentMode: .fit)
                        .padding(.vertical, 8)
                        .accessibilityHidden(true)
                    Divider()
                    HStack(alignment: .top, spacing: 20) {
                        Text("A\(indice % 4 + 1)")
                            .font(.system(.title3, design: .monospaced))
                            .foregroundStyle(ciliegia)
                            .frame(width: 38, alignment: .leading)
                            .padding(.top, 8)
                        VStack(alignment: .leading, spacing: 3) {
                            Button { pannello = .dettaglio } label: {
                                Text(disco.title).font(.system(size: 34, design: .serif))
                                    .multilineTextAlignment(.leading)
                            }.accessibilityHint("Apre i dettagli dell’edizione")
                            Text(disco.artist).font(.title3)
                            Text(disco.metadata).font(.footnote).foregroundStyle(secondario).padding(.top, 4)
                        }
                    }.padding(.top, 12)
                    HStack(spacing: 8) {
                        Button { scegli(indice - 1) } label: { freccia("chevron.left") }
                            .accessibilityLabel("Copertina precedente")
                        Button("Apri edizione") { pannello = .dettaglio }
                            .font(.headline).foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(ciliegia, in: RoundedRectangle(cornerRadius: 6))
                        Button { scegli(indice + 1) } label: { freccia("chevron.right") }
                            .accessibilityLabel("Copertina successiva")
                    }.padding(.top, 16)
                    HStack {
                        Link("Data provided by Discogs.", destination: disco.url)
                            .underline().font(.footnote).foregroundStyle(secondario)
                        Spacer(minLength: 8)
                        Button("Pesca un disco") {
                            if dischi.count > 1 { scegli(indice + Int.random(in: 1..<dischi.count)) }
                        }.foregroundStyle(ciliegia).font(.subheadline).frame(minHeight: 44)
                    }

                } else {
                    ContentUnavailableView("Catalogo non disponibile", systemImage: "opticaldisc")
                }
            }.padding(.horizontal, min(margine, 28)).padding(.bottom)
        }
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
        .tint(ciliegia).preferredColorScheme(.light)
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
                            VStack(alignment: .leading) {
                                Text(dischi[i].title).font(.headline)
                                Text(dischi[i].artist)
                                Text(dischi[i].metadata).font(.caption)
                            }
                        }
                    }.searchable(text: $query, prompt: "Artista, titolo o catalogo")
                    .navigationTitle("Cerca nei dischi")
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
                            Label(panel == .ricerca ? LocalizedStringKey("Chiudi") : LocalizedStringKey("Alla collezione"),
                                  systemImage: "chevron.left")
                        }
                    }
                }
            }
        }
    }

    private func freccia(_ nome: String) -> some View {
        Image(systemName: nome).frame(width: 44, height: 44)
    }

}
