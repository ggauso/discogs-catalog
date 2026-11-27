import SwiftUI

struct Disco: Decodable, Identifiable {
    let id: Int
    let title, artist, format, code, cover: String
    let year: Int
    var metadata: String {
        [year > 0 ? String(year) : "", format, code].filter { !$0.isEmpty }.joined(separator: " · ")
    }
    var url: URL { URL(string: "https://www.discogs.com/release/\(id)")! }
}

@main
struct VinileA1App: App {
    var body: some Scene {
        WindowGroup { Collezione() }
    }
}

private let carta = Color(red: 0.965, green: 0.941, blue: 0.902)
private let inchiostro = Color(red: 0.19, green: 0.15, blue: 0.13)
private let secondario = Color(red: 0.40, green: 0.35, blue: 0.31)
private let ciliegia = Color(red: 0.51, green: 0.20, blue: 0.17)
private enum Pannello: String, Identifiable {
    case ricerca, dettaglio
    var id: Self { self }
}

struct Collezione: View {
    private let dischi: [Disco] = {
        guard let url = Bundle.main.url(forResource: "Catalogo", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Disco].self, from: data)) ?? []
    }()
    @State private var indice = 0
    @State private var caricato = false
    @State private var sulPiatto = false
    @State private var pannello: Pannello?
    @State private var query = ""
    @Environment(\.accessibilityReduceMotion) private var riduci
    @ScaledMetric private var margine: CGFloat = 20

    private func scegli(_ posizione: Int) {
        indice = (posizione + dischi.count) % dischi.count
        caricato = false
        sulPiatto = false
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
                    Text("\(dischi.count) dischi").monospacedDigit()
                }.font(.subheadline).foregroundStyle(secondario)
                if !dischi.isEmpty {
                    let disco = dischi[indice]
                    BancoView(disco: disco, seguente: dischi[(indice + 1) % dischi.count],
                              posizione: indice % 4, caricato: caricato, riduci: riduci,
                              sfoglia: { scegli(indice + $0) },
                              tasto: { slot in
                                  let i = indice / 4 * 4 + slot
                                  if i < dischi.count { scegli(i) }
                              }, dettagli: { pannello = .dettaglio }, sulPiatto: { sulPiatto = true })
                        .aspectRatio(1.19, contentMode: .fit)
                        .padding(.vertical, 12)
                        .accessibilityHidden(true)
                    Divider()
                    HStack {
                        Text("A\(indice % 4 + 1)").foregroundStyle(ciliegia).bold()
                        Text(caricato ? (sulPiatto ? "Sul piatto" : "Caricamento") : "\(indice + 1) di \(dischi.count)")
                            .foregroundStyle(secondario)
                        Spacer()
                        Button { scegli(indice - 1) } label: { freccia("chevron.left") }
                            .accessibilityLabel("Copertina precedente")
                        Button { scegli(indice + 1) } label: { freccia("chevron.right") }
                            .accessibilityLabel("Copertina successiva")
                    }.font(.subheadline.monospacedDigit())
                    Button { pannello = .dettaglio } label: {
                        Text(disco.title).font(.system(.title, design: .serif)).multilineTextAlignment(.leading)
                    }.accessibilityHint("Apre i dettagli dell’edizione")
                    Text(disco.artist).font(.title3)
                    Text(disco.metadata).font(.footnote).foregroundStyle(secondario).padding(.top, 4)
                    ViewThatFits(in: .horizontal) {
                        HStack { azioni }
                        VStack(alignment: .leading) { azioni }
                    }.padding(.vertical, 16)
                    Divider()
                    HStack {
                        Text("Collezione di prova")
                        Spacer()
                        Link("Discogs ↗", destination: disco.url)
                    }.font(.footnote).foregroundStyle(secondario).padding(.top, 12)
                } else {
                    ContentUnavailableView("Catalogo non disponibile", systemImage: "opticaldisc")
                }
            }.padding(.horizontal, min(margine, 28)).padding(.bottom)
        }
        .background(carta.ignoresSafeArea()).foregroundStyle(inchiostro)
        .tint(ciliegia).preferredColorScheme(.light)
        .sheet(item: $pannello) { panel in
            NavigationStack {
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
                    let row = dischi[indice]
                    List {
                        Section { Text(row.title).font(.title); Text(row.artist) }
                        Section {
                            if row.year > 0 { LabeledContent("Anno", value: String(row.year)) }
                            LabeledContent("Formato", value: row.format)
                            LabeledContent("Catalogo", value: row.code)
                            Link("Edizione su Discogs ↗", destination: row.url)
                        }
                    }.navigationTitle("Edizione")
                }
            }.overlay(alignment: .topTrailing) {
                Button("Chiudi") { pannello = nil }.padding()
            }.presentationDragIndicator(.visible)
        }
    }

    private func freccia(_ nome: String) -> some View {
        Image(systemName: nome).frame(width: 44, height: 44)
    }

    @ViewBuilder private var azioni: some View {
        Button(caricato ? "Torna alle copertine" : "Carica disco") { sulPiatto = false; caricato.toggle() }
            .buttonStyle(.borderedProminent).foregroundStyle(.white).controlSize(.large)
        Button("Pesca un disco") {
            if dischi.count > 1 { scegli(indice + Int.random(in: 1..<dischi.count)) }
        }.buttonStyle(.bordered).controlSize(.large)
    }
}
