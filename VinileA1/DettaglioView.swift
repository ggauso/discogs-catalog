import SwiftUI

struct DettaglioView: View {
    let disco: Disco
    @ObservedObject var session: DiscogsSession
    var publicClient: DiscogsClient? = nil
    var demo = false
    var inPannello = false

    @State private var release: DiscogsClient.Release?
    @State private var loading = false
    @State private var error: String?
    @State private var showingListening = false
    @State private var listeningURLs: [String: URL] = [:]

    private var edition: String {
        let year = release?.year ?? disco.year
        return [year > 0 ? String(year) : nil,
         release?.country, disco.format.isEmpty ? nil : disco.format]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var catalog: String {
        let labels = (release?.labels ?? []).map { [$0.name, $0.catno ?? ""].filter { !$0.isEmpty }.joined(separator: " · ") }
        return labels.isEmpty ? disco.code : labels.joined(separator: ", ")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if inPannello {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(disco.instanceID != nil ? LocalizedStringKey("Edizione in collezione") : LocalizedStringKey("Edizione Discogs"))
                            .font(.footnote).foregroundStyle(ciliegia)
                        Text(disco.title).font(.system(.title, design: .serif))
                        Text(disco.artist).font(.subheadline)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 24).padding(.bottom, 20)
                    Divider()
                    row("Catalogo", value: disco.code.isEmpty ? (release?.labels ?? []).compactMap(\.catno).joined(separator: ", ") : disco.code)
                    Divider()
                    row("Stampa", value: edition)
                    Divider()
                    row("Etichetta", value: (release?.labels ?? []).map(\.name).joined(separator: ", ").isEmpty ? (disco.label ?? "") : (release?.labels ?? []).map(\.name).joined(separator: ", "))
                    Divider()
                } else {
                    HStack(alignment: .top, spacing: 16) {
                        AsyncImage(url: URL(string: disco.cover)) { phase in
                            if let image = phase.image {
                                image.resizable().scaledToFit()
                            } else {
                                Rectangle().fill(Color.secondary.opacity(0.12))
                                    .overlay(Image(systemName: "opticaldisc").foregroundStyle(.secondary))
                            }
                        }
                        .frame(width: 112, height: 112)
                        VStack(alignment: .leading, spacing: 8) {
                            Text(disco.title).font(.system(.title, design: .serif))
                            Text(disco.artist).font(.headline)
                            Text(disco.instanceID != nil || session.copies.contains(where: { $0.id == disco.id })
                                 ? LocalizedStringKey("In collezione") : LocalizedStringKey("Edizione Discogs"))
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 24)
                    Divider()
                    row("Edizione", value: edition)
                    Divider()
                    row("Catalogo", value: catalog)
                    Divider()
                }
                if disco.instanceID != nil && !inPannello {
                NavigationLink {
                    NoteCopiaView(disco: disco, session: session)
                } label: {
                    HStack {
                        Text("Note della copia")
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Divider()
                }

                Text("Scaletta")
                    .font(.system(.title2, design: .serif))
                    .padding(.top, 24)
                    .padding(.bottom, 12)

                if loading {
                    ProgressView("Caricamento della scaletta")
                } else if let error {
                    Text(LocalizedStringKey(error)).font(.footnote)
                    Button("Riprova") { Task { await load() } }
                        .padding(.top, 8)
                } else if let tracks = release?.tracklist, !tracks.isEmpty {
                    ForEach(Array(tracks.enumerated()), id: \.offset) { _, track in
                        HStack(alignment: .top, spacing: 12) {
                            Text(track.position ?? "")
                                .foregroundStyle(ciliegia)
                                .frame(width: 34, alignment: .leading)
                            Text(track.title)
                            Spacer()
                            if let duration = track.duration, !duration.isEmpty {
                                Text(duration).foregroundStyle(.secondary)
                            }
                        }
                        .font(.subheadline)
                        .padding(.vertical, 4)
                    }
                } else if release != nil {
                    Text("Scaletta non disponibile su Discogs.").font(.subheadline).foregroundStyle(.secondary)
                }

                if !demo {
                    if listeningURLs.isEmpty {
                        if inPannello {
                            Button("Collega album o playlist") { showingListening = true }
                                .frame(minHeight: 44).padding(.top, 16)
                        } else {
                            Button("Collega album o playlist") { showingListening = true }
                                .buttonStyle(.borderedProminent)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, 24)
                        }
                    } else {
                        ForEach(["Apple Music", "Spotify"], id: \.self) { service in
                            if let url = listeningURLs[service] {
                                Link("Apri in \(service)", destination: url)
                                    .buttonStyle(.borderedProminent)
                                    .padding(.top, 12)
                            }
                        }
                        Button("Modifica collegamento") { showingListening = true }
                            .padding(.top, 12)
                    }

                }

                Link("Data provided by Discogs.", destination: disco.url)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.top, 28)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 30)
        }
        .background(carta.ignoresSafeArea())
        .foregroundStyle(inchiostro)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: disco.id) {
            refreshListening()
            await load()
        }
        .sheet(isPresented: $showingListening, onDismiss: refreshListening) {
            if let account = session.identity?.id {
                CollegaAscoltoView(account: account, release: disco.id)
            }
        }
    }

    private func row(_ title: LocalizedStringKey, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(title).foregroundStyle(.secondary).frame(width: 100, alignment: .leading)
            (value.isEmpty ? Text("Non disponibile") : Text(value))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.subheadline)
        .padding(.vertical, 12)
    }

    private func refreshListening() {
        guard let account = session.identity?.id else { return }
        var urls: [String: URL] = [:]
        for service in ["Apple Music", "Spotify"] {
            let key = "listening.\(account).\(disco.id).\(service)"
            if let value = UserDefaults.standard.string(forKey: key), let url = URL(string: value) {
                urls[service] = url
            }
        }
        listeningURLs = urls
    }

    @MainActor
    private func load() async {
        loading = true
        error = nil
        release = nil
        defer { if !Task.isCancelled { loading = false } }
        do {
            let loaded: DiscogsClient.Release
            if demo {
                guard let publicClient else { throw DiscogsClient.Failure.invalidResponse }
                loaded = try await publicClient.release(id: disco.id)
            } else {
                loaded = try await session.release(id: disco.id)
            }
            guard !Task.isCancelled else { return }
            release = loaded
        } catch {
            guard !Task.isCancelled else { return }
            self.error = "Impossibile caricare l’edizione. Controlla la connessione."
        }
    }
}

struct NoteCopiaView: View {
    let disco: Disco
    @ObservedObject var session: DiscogsSession

    @Environment(\.dismiss) private var dismiss
    @State private var fieldNames: [Int: String] = [:]
    @State private var folderNames: [Int: String] = [:]
    @State private var loadError = false

    private var copy: DiscogsClient.CollectionItem? {
        session.copies.first { $0.instance_id == disco.instanceID }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("La mia copia")
                    .font(.system(.largeTitle, design: .serif))
                    .padding(.vertical, 28)
                Divider()
                row("Cartella", value: copy?.folder_id.flatMap { folderNames[$0] } ?? "")
                Divider()
                row("Catalogo", value: disco.code)
                Divider()
                Text("Note della copia")
                    .font(.system(.title2, design: .serif))
                    .padding(.top, 28)
                    .padding(.bottom, 14)
                if let notes = copy?.notes, !notes.isEmpty {
                    ForEach(Array(notes.enumerated()), id: \.offset) { _, note in
                        VStack(alignment: .leading, spacing: 4) {
                            if let name = fieldNames[note.field_id] {
                                Text(name).font(.caption).foregroundStyle(.secondary)
                            }
                            Text(note.value)
                        }
                        .padding(.bottom, 12)
                    }
                } else {
                    Text("Nessuna nota disponibile.").foregroundStyle(.secondary)
                }
                if loadError {
                    Text("Alcuni dati della copia non sono disponibili.")
                        .font(.footnote).foregroundStyle(.secondary).padding(.top, 8)
                }
                Button("Torna all’edizione") { dismiss() }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 36)
            }
            .padding(.horizontal, 20)
        }
        .background(carta.ignoresSafeArea())
        .foregroundStyle(inchiostro)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            do { fieldNames = try await session.fieldNames() }
            catch { loadError = true }
            do { folderNames = try await session.folderNames() }
            catch { loadError = true }
        }
    }

    private func row(_ title: LocalizedStringKey, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(title).foregroundStyle(.secondary).frame(width: 100, alignment: .leading)
            (value.isEmpty ? Text("Non disponibile") : Text(value)).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 12)
    }
}

struct CollegaAscoltoView: View {
    let account: Int
    let release: Int
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var savedServices: Set<String> = []

    private var destination: (service: String, kind: String)? {
        guard let url = URLComponents(string: input.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "https",
              url.user == nil, url.password == nil,
              let host = url.host?.lowercased() else { return nil }
        let service: String
        switch host {
        case "music.apple.com": service = "Apple Music"
        case "open.spotify.com": service = "Spotify"
        default: return nil
        }
        let parts = url.path.split(separator: "/")
        guard let index = parts.firstIndex(where: { $0 == "album" || $0 == "playlist" }),
              parts.index(after: index) < parts.endIndex else { return nil }
        return (service, parts[index] == "album" ? "Album" : "Playlist")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Collegamento") {
                    TextField("Incolla il link condiviso", text: $input, axis: .vertical)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if let destination {
                        LabeledContent("Servizio", value: destination.service)
                        LabeledContent("Destinazione", value: destination.kind)
                    } else if !input.isEmpty {
                        Text("Usa un link a un album o a una playlist Apple Music o Spotify.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section {
                    Button("Salva collegamento") {
                        guard let destination else { return }
                        let key = "listening.\(account).\(release).\(destination.service)"
                        UserDefaults.standard.set(input.trimmingCharacters(in: .whitespacesAndNewlines), forKey: key)
                        dismiss()
                    }
                    .disabled(destination == nil)
                }
                Section("Collegamenti salvati") {
                    ForEach(["Apple Music", "Spotify"], id: \.self) { service in
                        let key = "listening.\(account).\(release).\(service)"
                        if savedServices.contains(service) {
                            Button("Rimuovi \(service)", role: .destructive) {
                                UserDefaults.standard.removeObject(forKey: key)
                                savedServices.remove(service)
                            }
                        }
                    }
                }
            }
            .onAppear {
                savedServices = Set(["Apple Music", "Spotify"].filter {
                    UserDefaults.standard.string(forKey: "listening.\(account).\(release).\($0)") != nil
                })
            }
            .navigationTitle("Collega ascolto")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Chiudi") { dismiss() }
                }
            }
        }
    }
}
