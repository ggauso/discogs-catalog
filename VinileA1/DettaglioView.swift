import AuthenticationServices
import SwiftUI

struct DettaglioView: View {
    let disco: Disco
    @ObservedObject var session: DiscogsSession
    var publicClient: DiscogsClient? = nil
    var demo = false
    var inWishlist = false
    var inPannello = false
    var searchMasterID: Int? = nil
    var onSearchAgain: (() -> Void)? = nil
    var onReturnToResults: (() -> Void)? = nil
    var returnLabel: LocalizedStringKey = "Ai risultati"
    @Environment(\.duoAperto) private var duoAperto
    @Environment(\.navigazioneLaterale) private var navigazioneLaterale

    @State private var release: DiscogsClient.Release?
    @State private var loading = false
    @State private var error: String?
    @State private var showingListening = false
    @State private var listeningURLs: [String: URL] = [:]
    @State private var preferredService = "ask"
    @State private var showingAddCopy = false
    @State private var addMessage: String?
    @State private var addTitle: String?
    @State private var addedFolder: String?
    @State private var showingConfirmation = false
    @State private var confirmRemoval = false
    @State private var removalError = false
    @Environment(\.dismiss) private var dismiss

    private var copyCount: Int { session.copies.filter { $0.id == disco.id }.count }

    private var masterID: Int? {
        if let id = release?.master_id { return id > 0 ? id : nil }
        return searchMasterID.flatMap { $0 > 0 ? $0 : nil }
    }

    private var displayedDisco: Disco {
        let artists = (release?.artists ?? []).map(\.name).filter { !$0.isEmpty }.joined(separator: ", ")
        let formats = (release?.formats ?? []).flatMap { [$0.name] + ($0.descriptions ?? []) }
            .filter { !$0.isEmpty }.joined(separator: ", ")
        let images = release?.images ?? []
        let image = (images.first { $0.type == "primary" } ?? images.first)?.uri
        let cover = image.flatMap { URL(string: $0)?.scheme == "https" ? $0 : nil } ?? disco.cover
        return Disco(id: disco.id, instanceID: disco.instanceID,
                     title: release?.title.flatMap { $0.isEmpty ? nil : $0 } ?? disco.title,
                     artist: artists.isEmpty ? disco.artist : artists,
                     format: formats.isEmpty ? disco.format : formats,
                     code: disco.code, cover: cover, year: release?.year ?? disco.year, label: disco.label)
    }

    private var edition: String {
        let year = release?.year ?? disco.year
        return [year > 0 ? String(year) : nil,
         release?.country, displayedDisco.format.isEmpty ? nil : displayedDisco.format]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var catalog: String {
        let labels = (release?.labels ?? []).map { [$0.name, $0.catno ?? ""].filter { !$0.isEmpty }.joined(separator: " · ") }
        return labels.isEmpty ? disco.code : labels.joined(separator: ", ")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if navigazioneLaterale && !duoAperto, let onReturnToResults {
                    Button(action: onReturnToResults) {
                        Label(returnLabel, systemImage: "chevron.left")
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(ciliegia)
                }
                if inPannello {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(disco.instanceID != nil ? LocalizedStringKey("Edizione in collezione") : LocalizedStringKey("Edizione Discogs"))
                            .font(.footnote).foregroundStyle(ciliegia)
                        Text(displayedDisco.title).font(.system(.title, design: .serif))
                        Text(displayedDisco.artist).font(.subheadline)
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
                        AsyncImage(url: URL(string: displayedDisco.cover)) { phase in
                            if let image = phase.image {
                                image.resizable().scaledToFit()
                            } else if case .failure = phase, displayedDisco.cover != disco.cover {
                                AsyncImage(url: URL(string: disco.cover)) { fallback in
                                    if let image = fallback.image { image.resizable().scaledToFit() }
                                    else { Rectangle().fill(Color.secondary.opacity(0.12)).overlay(Image(systemName: "opticaldisc").foregroundStyle(.secondary)) }
                                }
                            } else {
                                Rectangle().fill(Color.secondary.opacity(0.12))
                                    .overlay(Image(systemName: "opticaldisc").foregroundStyle(.secondary))
                            }
                        }
                        .frame(width: 112, height: 112)
                        VStack(alignment: .leading, spacing: 8) {
                            Text(displayedDisco.title).font(.system(.title, design: .serif))
                            Text(displayedDisco.artist).font(.headline)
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
                if (disco.instanceID != nil && !inPannello) || (!demo && masterID != nil) {
                    VStack(spacing: 8) {
                        if disco.instanceID != nil && !inPannello {
                            NavigationLink {
                                NoteCopiaView(disco: disco, session: session)
                            } label: {
                                Label("Note della copia", systemImage: "note.text")
                            }
                            .buttonStyle(AzioneRicercaStyle(primary: false))
                        }
                        if !demo, let masterID {
                            NavigationLink {
                                VersioniDiscogs(masterID: masterID, title: displayedDisco.title, artist: displayedDisco.artist, session: session,
                                               onSearchAgain: onSearchAgain, onReturnToResults: onReturnToResults, returnLabel: returnLabel)
                            } label: {
                                Label("Confronta le versioni", systemImage: "square.stack")
                            }
                            .buttonStyle(AzioneRicercaStyle(primary: false))
                        }
                    }
                    .padding(.vertical, 16)
                }
                if !demo && disco.instanceID == nil {
                    VStack(alignment: .leading, spacing: 8) {
                        if copyCount > 0 { Text("Copie in collezione: \(copyCount)").font(.subheadline) }
                        if session.wantedIDs?.contains(disco.id) == true { Text("In wishlist").font(.subheadline) }
                        if let master = masterID {
                            if session.copies.contains(where: { $0.id != disco.id && $0.basic_information.master_id == master }) {
                                Text("Altra edizione in collezione").font(.subheadline)
                            }
                            if session.wantedMasters.contains(where: { $0.key != disco.id && $0.value == master }) {
                                Text("Altra edizione in wishlist").font(.subheadline)
                            }
                        }
                        if session.incomplete || session.loading || session.wantedIDs == nil {
                            Text("Stato della raccolta non completo").font(.footnote).foregroundStyle(.secondary)
                        }
                        Button(copyCount > 0 ? LocalizedStringKey("Aggiungi un’altra copia") : LocalizedStringKey("Aggiungi alla collezione")) {
                            showingAddCopy = true
                        }
                        .buttonStyle(AzioneRicercaStyle(primary: true))
                        .disabled(session.savingRelease)
                        Button("Aggiungi alla wishlist") {
                            Task {
                                if await session.addWant(releaseID: disco.id) {
                                    addTitle = "Aggiunto alla wishlist"
                                    addMessage = [disco.title, edition, catalog].filter { !$0.isEmpty }.joined(separator: " · ")
                                    addedFolder = nil
                                    showingConfirmation = true
                                } else {
                                    addTitle = "Wishlist non aggiornata"
                                    addMessage = "Controlla la wishlist su Discogs prima di riprovare."
                                }
                            }
                        }
                        .buttonStyle(AzioneRicercaStyle(primary: false))
                        .disabled(session.savingRelease || session.wantedIDs?.contains(disco.id) == true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 16)
                    Divider()
                }
                if !demo, session.identity != nil {
                    ValoreEdizioneView(releaseID: disco.id, session: session, releaseURL: disco.url,
                                      copyID: disco.instanceID)
                    Divider()
                }
                Text("Scaletta")
                    .font(.system(.title2, design: .serif))
                    .padding(.top, 24)
                    .padding(.bottom, 12)

                if loading {
                    CaricamentoVinile(titolo: "Caricamento della scaletta")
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
                        Button("Collega album o playlist") { showingListening = true }
                            .buttonStyle(AzioneRicercaStyle(primary: false))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, inPannello ? 16 : 24)
                    } else {
                        ForEach(visibleListeningServices, id: \.self) { service in
                            if let url = listeningURLs[service] {
                                Link("Apri in \(service)", destination: url)
                                    .buttonStyle(AzioneRicercaStyle(primary: false))
                                    .padding(.top, 12)
                                    #if DEBUG
                                    .accessibilityIdentifier(identificatoreAscoltoDiProva(url))
                                    #endif
                            }
                        }
                        if listeningURLs.count > 1, preferredService != "ask", listeningURLs[preferredService] != nil {
                            Menu("Altri servizi") {
                                ForEach(["Apple Music", "Spotify"].filter { $0 != preferredService }, id: \.self) { service in
                                    if let url = listeningURLs[service] { Link("Apri in \(service)", destination: url) }
                                }
                            }.padding(.top, 12)
                        }
                        Button("Modifica collegamento") { showingListening = true }
                            .padding(.top, 12)
                    }

                }

                if !demo && (disco.instanceID != nil || inWishlist || session.wantedIDs?.contains(disco.id) == true) {
                    Divider().padding(.top, 28)
                    Button(role: .destructive) {
                        confirmRemoval = true
                    } label: {
                        Label(disco.instanceID != nil ? LocalizedStringKey("Rimuovi questa copia") : LocalizedStringKey("Rimuovi dalla wishlist"), systemImage: "trash")
                            .frame(minHeight: 44)
                    }
                    .disabled(session.savingRelease)
                    .foregroundStyle(ciliegia)
                    .padding(.top, 8)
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
        .modifier(BarraNavigazioneCarta())
        .onAppear { refreshListening() }
        .task(id: disco.id) {
            refreshListening()
            await load()
        }
        .fullScreenCover(isPresented: $showingListening, onDismiss: refreshListening) {
            if let account = session.identity?.id {
                CollegaAscoltoView(account: account, release: disco.id,
                                   title: displayedDisco.title,
                                   artist: release?.artists?.first?.name ?? displayedDisco.artist,
                                   tracks: (release?.tracklist ?? []).filter { $0.type_ == nil || $0.type_ == "track" }.map(\.title))
            }
        }
        .fullScreenCover(isPresented: $showingAddCopy, onDismiss: {
            if addTitle == "Copia aggiunta" || addTitle == "Seconda copia aggiunta" || addTitle == "Altra copia aggiunta" { showingConfirmation = true }
        }) {
            AggiungiCopiaView(disco: displayedDisco, session: session, edition: edition, catalog: catalog, copyCount: copyCount) { title, message, folder in
                addTitle = title
                addMessage = message
                addedFolder = folder
            }
        }
        .fullScreenCover(isPresented: $showingConfirmation, onDismiss: { addTitle = nil }) {
            ConfermaAggiuntaView(title: addTitle ?? "", disco: displayedDisco, edition: edition, catalog: catalog, folder: addedFolder, onSearchAgain: onSearchAgain)
        }
        .alert(disco.instanceID != nil
               ? LocalizedStringKey("Rimuovere questa copia dalla collezione?")
               : LocalizedStringKey("Rimuovere questa edizione dalla wishlist?"),
               isPresented: $confirmRemoval) {
            Button("Annulla", role: .cancel) {}
            Button("Rimuovi", role: .destructive) {
                Task {
                    let success: Bool
                    if let instance = disco.instanceID { success = await session.removeCopy(instanceID: instance) }
                    else { success = await session.removeWant(releaseID: disco.id) }
                    if success { dismiss() } else { removalError = true }
                }
            }
        }
        .alert("Rimozione non confermata", isPresented: $removalError) {
            Button("OK", role: .cancel) { }
        } message: { Text("Controlla lo stato su Discogs prima di riprovare.") }
        .alert(LocalizedStringKey(addTitle ?? ""), isPresented: Binding(get: { addTitle == "Wishlist non aggiornata" }, set: { if !$0 { addTitle = nil } })) {
            Button("OK", role: .cancel) { addTitle = nil }
        } message: { Text(LocalizedStringKey(addMessage ?? "")) }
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
        preferredService = UserDefaults.standard.string(forKey: "musicService.\(account)") ?? "ask"
        var urls: [String: URL] = [:]
        for service in ["Apple Music", "Spotify"] {
            let key = "listening.\(account).\(disco.id).\(service)"
            if let value = UserDefaults.standard.string(forKey: key), let url = URL(string: value) {
                urls[service] = url
            }
        }
        listeningURLs = urls
    }

    private var visibleListeningServices: [String] {
        if listeningURLs.count > 1, preferredService != "ask", listeningURLs[preferredService] != nil {
            return [preferredService]
        }
        return ["Apple Music", "Spotify"].filter { listeningURLs[$0] != nil }
    }

    #if DEBUG
    private func identificatoreAscoltoDiProva(_ url: URL) -> String {
        guard ProcessInfo.processInfo.arguments.contains("--ui-test-spotify-catalog"),
              url.absoluteString == "https://open.spotify.com/album/FixtureSpotifyDeluxe" else { return "" }
        return "spotify-linked-fixture-deluxe"
    }
    #endif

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

private struct AzioneRicercaStyle: ButtonStyle {
    let primary: Bool
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.medium))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 48)
            .foregroundStyle(primary ? Color.white : inchiostro)
            .background(primary ? Color(red: 0.51, green: 0.227, blue: 0.196) : .clear, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(primary ? .clear : Color(red: 0.80, green: 0.75, blue: 0.69), lineWidth: 1))
            .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.45)
    }
}

private struct ConfermaAggiuntaView: View {
    let title: String
    let disco: Disco
    let edition: String
    let catalog: String
    let folder: String?
    let onSearchAgain: (() -> Void)?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(LocalizedStringKey(title)).font(.system(.largeTitle, design: .serif))
                    HStack(alignment: .top, spacing: 16) {
                        AsyncImage(url: URL(string: disco.cover)) { phase in
                            if let image = phase.image { image.resizable().scaledToFit() }
                            else { Rectangle().fill(Color.secondary.opacity(0.12)).overlay(Image(systemName: "opticaldisc")) }
                        }.frame(width: 96, height: 96)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(disco.title).font(.system(.title2, design: .serif))
                            Text(disco.artist).font(.subheadline)
                        }
                    }
                    VStack(spacing: 0) {
                        Divider()
                        confirmationRow("Formato", value: edition)
                        Divider()
                        confirmationRow("Catalogo", value: catalog)
                        if let folder { Divider(); confirmationRow("Cartella", value: folder) }
                        Divider()
                    }
                    Button("Cerca un altro disco") {
                        dismiss()
                        onSearchAgain?()
                    }.buttonStyle(AzioneRicercaStyle(primary: true))
                    Link("Data provided by Discogs.", destination: disco.url).font(.footnote).underline()
                }
                .padding(20)
            }
            .background(carta.ignoresSafeArea())
            .foregroundStyle(inchiostro)
            .modifier(BarraNavigazioneCarta())
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { dismiss() } } }
        }
    }

    private func confirmationRow(_ label: LocalizedStringKey, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(label).foregroundStyle(.secondary).frame(width: 100, alignment: .leading)
            Text(value.isEmpty ? "—" : value).frame(maxWidth: .infinity, alignment: .leading)
        }.font(.subheadline).padding(.vertical, 12)
    }
}

struct AggiungiCopiaView: View {
    let disco: Disco
    @ObservedObject var session: DiscogsSession
    let edition: String
    let catalog: String
    let copyCount: Int
    let completed: (String, String, String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var folders: [Int: String] = [:]
    @State private var folderID: Int?
    @State private var loading = true
    @State private var error: String?
    @State private var foundInstance: Int?
    @State private var confirmingNoCopy = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Edizione").font(.system(.title2, design: .serif))
                    VStack(alignment: .leading, spacing: 0) {
                        Divider()
                        Text(disco.title).frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        if !edition.isEmpty { Divider(); Text(edition).frame(maxWidth: .infinity, minHeight: 48, alignment: .leading) }
                        if !catalog.isEmpty { Divider(); Text(catalog).frame(maxWidth: .infinity, minHeight: 48, alignment: .leading) }
                        Divider()
                    }
                    if session.hasPendingCopy(releaseID: disco.id) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("L’aggiunta potrebbe essere riuscita. Verifica le copie su Discogs prima di riprovare.")
                            if let username = session.identity?.username {
                                Link("Apri la collezione su Discogs", destination: URL(string: "https://www.discogs.com/user")!.appendingPathComponent(username).appendingPathComponent("collection"))
                            }
                            Button("Verifica le copie") { Task { await reconcile() } }
                                .buttonStyle(AzioneRicercaStyle(primary: true)).disabled(session.savingRelease)
                            Button("Ho verificato: nessuna nuova copia") { confirmingNoCopy = true }
                                .buttonStyle(AzioneRicercaStyle(primary: false)).disabled(session.savingRelease)
                            if let error { Text(LocalizedStringKey(error)).font(.footnote) }
                        }
                    } else {
                        Text("Cartella").font(.system(.title2, design: .serif))
                        if loading { ProgressView() }
                        else if let folderID {
                            Picker("Cartella", selection: Binding(get: { folderID }, set: { self.folderID = $0 })) {
                                ForEach(folders.keys.sorted(), id: \.self) { id in Text(folders[id] ?? "").tag(id) }
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }
                        if let error {
                            Text(LocalizedStringKey(error)).font(.footnote)
                            Button("Riprova") { Task { await loadFolders() } }
                        }
                        Button(copyCount > 0 ? LocalizedStringKey("Aggiungi un’altra copia") : LocalizedStringKey("Aggiungi alla collezione")) {
                            Task { await add() }
                        }
                        .buttonStyle(AzioneRicercaStyle(primary: true))
                        .disabled(folderID == nil || session.savingRelease)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(carta.ignoresSafeArea())
            .foregroundStyle(inchiostro)
            .navigationTitle("Aggiungi copia")
            .modifier(BarraNavigazioneCarta())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { dismiss() } } }
            .task { await loadFolders() }
            .confirmationDialog("Hai riconosciuto questa copia su Discogs?", isPresented: Binding(get: { foundInstance != nil }, set: { if !$0 { foundInstance = nil } }), titleVisibility: .visible) {
                Button("Conferma la copia") {
                    guard let instanceID = foundInstance else { return }
                    Task {
                        await session.confirmReconciledCopy(releaseID: disco.id, instanceID: instanceID)
                        completed("Copia aggiunta", disco.title, nil); dismiss()
                    }
                }
                Button("Annulla", role: .cancel) { foundInstance = nil }
            } message: {
                Text("È stata trovata una nuova istanza (ID \(String(foundInstance ?? 0))). Verifica su Discogs che sia quella appena aggiunta.")
            }
            .confirmationDialog("Hai controllato le copie su Discogs?", isPresented: $confirmingNoCopy, titleVisibility: .visible) {
                Button("Confermo: nessuna nuova copia") { session.clearPendingAfterUserCheck(releaseID: disco.id); error = nil }
                Button("Annulla", role: .cancel) {}
            } message: {
                Text("Potrai riprovare ad aggiungere la copia. Se era già stata registrata, un nuovo invio creerà un duplicato.")
            }
        }
    }

    @MainActor private func loadFolders() async {
        loading = true; error = nil
        defer { loading = false }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-test-search-editions") {
            folders = [1: "Senza categoria"]; folderID = 1
            return
        }
        #endif
        do {
            folders = try await session.folderNames().filter { $0.key != 0 }
            folderID = folders[1] != nil ? 1 : folders.keys.sorted().first
            if folderID == nil { error = "Nessuna cartella disponibile" }
        } catch { self.error = "Impossibile caricare le cartelle" }
    }

    @MainActor private func add() async {
        guard let folderID else { return }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-test-search-editions") &&
            !ProcessInfo.processInfo.arguments.contains("--ui-test-copy-timeout") {
            completed("Copia aggiunta", disco.title, folders[folderID])
            dismiss()
            return
        }
        #endif
        let result = await session.addCopy(releaseID: disco.id, folderID: folderID)
        switch result {
        case .added(_, let previousCount):
            let title = previousCount == 0 ? "Copia aggiunta" : (previousCount == 1 ? "Seconda copia aggiunta" : "Altra copia aggiunta")
            let message = [disco.title, edition, catalog, folders[folderID] ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
            completed(title, message, folders[folderID]); dismiss()
        case .found, .uncertain: error = nil
        case .unavailable: error = "Impossibile verificare le copie. Riprova."
        case .revoked: break
        }
    }

    @MainActor private func reconcile() async {
        switch await session.reconcileCopy(releaseID: disco.id) {
        case .found(let id): foundInstance = id
        case .added:
            completed("Copia aggiunta", disco.title, nil); dismiss()
        case .uncertain, .unavailable:
            error = "Non è possibile confermare l’aggiunta. Controlla le copie su Discogs."
        case .revoked: break
        }
    }
}

struct VersioniDiscogs: View {
    let masterID: Int
    let title: String
    let artist: String
    @ObservedObject var session: DiscogsSession
    var onSearchAgain: (() -> Void)? = nil
    var onReturnToResults: (() -> Void)? = nil
    var returnLabel: LocalizedStringKey = "Ai risultati"
    @Environment(\.duoAperto) private var duoAperto
    @Environment(\.navigazioneLaterale) private var navigazioneLaterale
    @State private var versions: [DiscogsClient.VersionsPage.Version] = []
    @State private var page = 0
    @State private var pages = 1
    @State private var loading = false
    @State private var error = false

    var body: some View {
        List {
            if navigazioneLaterale && !duoAperto, let onReturnToResults {
                Button(action: onReturnToResults) { Label(returnLabel, systemImage: "chevron.left") }
                    .foregroundStyle(ciliegia)
                    .listRowBackground(carta)
            }
            ForEach(versions) { version in
                NavigationLink {
                    DettaglioView(disco: Disco(id: version.id, instanceID: nil, title: version.title ?? title,
                        artist: artist, format: version.displayFormat, code: version.catno ?? "",
                        cover: version.thumb ?? "", year: Int(version.released ?? "") ?? 0,
                        label: version.label), session: session, onSearchAgain: onSearchAgain, onReturnToResults: onReturnToResults, returnLabel: returnLabel)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(version.title ?? title)
                        Text([version.displayFormat, version.released, version.country, version.label, version.catno]
                            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(.secondary)
                        if session.copies.contains(where: { $0.id == version.id }) {
                            Text("In collezione").font(.caption).foregroundStyle(ciliegia)
                        }
                        if session.wantedIDs?.contains(version.id) == true {
                            Text("In wishlist").font(.caption).foregroundStyle(ciliegia)
                        }
                        if session.incomplete || session.loading || session.wantedIDs == nil {
                            Text("Stato della raccolta non completo").font(.caption).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical, 4)
                }
                .listRowBackground(carta)
            }
            if loading { CaricamentoVinile(titolo: "Caricamento delle versioni").listRowBackground(carta) }
            if error { Button("Riprova") { Task { await load() } }.listRowBackground(carta) }
            if !loading && !error && page < pages {
                Button("Carica altre versioni") { Task { await load() } }.listRowBackground(carta)
            }
            if !loading && !error && page > 0 && versions.isEmpty { Text("Nessuna versione disponibile").listRowBackground(carta) }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(carta)
        .navigationTitle("Versioni")
        .modifier(BarraNavigazioneCarta())
        .task { if page == 0 { await load() } }
    }

    @MainActor private func load() async {
        guard !loading else { return }
        loading = true; error = false
        defer { loading = false }
        do {
            let response = try await session.versions(masterID: masterID, page: page + 1)
            var known = Set(versions.map(\.id))
            versions.append(contentsOf: response.versions.filter { known.insert($0.id).inserted })
            page = response.pagination.page; pages = response.pagination.pages
        } catch { self.error = true }
    }
}

struct NoteCopiaView: View {
    let disco: Disco
    @ObservedObject var session: DiscogsSession
    var mostraRitorno = true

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
                if mostraRitorno {
                    Button("Torna all’edizione") { dismiss() }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 36)
                }
            }
            .padding(.horizontal, 20)
        }
        .background(carta.ignoresSafeArea())
        .foregroundStyle(inchiostro)
        .navigationBarTitleDisplayMode(.inline)
        .modifier(BarraNavigazioneCarta())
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
    let title: String
    let artist: String
    let tracks: [String]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.webAuthenticationSession) private var browser
    @State private var input = ""
    @State private var savedServices: Set<String> = []
    @State private var spotifyToken: SpotifyCatalog.Token?
    @State private var searchingSpotify = false
    @State private var spotifyAlbums: [SpotifyCatalog.Album]?
    @State private var spotifyError: SpotifyCatalog.Failure?
    @State private var spotifyReplacement: URL?

    private let spotify = SpotifyCatalog()

    private var spotifyFixture: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("--ui-test-spotify-catalog")
        #else
        false
        #endif
    }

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
                if spotifyFixture || SpotifyCatalog.clientID != nil {
                    sezioneSpotify
                } else {
                    Section {
                        Link(destination: SpotifyCatalog.webSearch(title: title, artist: artist)) {
                            Label("Cerca album su Spotify", systemImage: "arrow.up.right")
                                .frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("spotify-search-external")
                    }
                    .listRowBackground(carta)
                }
                Section("Collegamento") {
                    TextField("", text: $input,
                              prompt: Text("Incolla il link condiviso").foregroundColor(inchiostro.opacity(0.72)),
                              axis: .vertical)
                        .accessibilityLabel("Incolla il link condiviso")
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
                .listRowBackground(carta)
                Section {
                    Button("Salva collegamento") {
                        guard let destination else { return }
                        salva(input.trimmingCharacters(in: .whitespacesAndNewlines), servizio: destination.service)
                    }
                    .disabled(destination == nil)
                }
                .listRowBackground(carta)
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
                .listRowBackground(carta)
            }
            .scrollContentBackground(.hidden)
            .background(carta.ignoresSafeArea())
            .onAppear {
                savedServices = Set(["Apple Music", "Spotify"].filter {
                    UserDefaults.standard.string(forKey: "listening.\(account).\(release).\($0)") != nil
                })
            }
            .navigationTitle("Collega ascolto")
            .modifier(BarraNavigazioneCarta())
            .navigationBarTitleDisplayMode(.inline)
            .task(id: searchingSpotify) {
                guard searchingSpotify else { return }
                await cercaSpotify()
            }
            .alert("Spotify non disponibile", isPresented: Binding(
                get: { spotifyError != nil }, set: { if !$0 { spotifyError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(spotifyError?.message ?? "Impossibile caricare i dati da Spotify. Riprova.")
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Chiudi") { dismiss() }
                }
            }
        }
    }

    private var sezioneSpotify: some View {
        Section {
            Button {
                searchingSpotify = true
            } label: {
                Label("Cerca album su Spotify", systemImage: "magnifyingglass")
                    .frame(minHeight: 44)
            }
            .disabled(searchingSpotify)
            .accessibilityIdentifier("spotify-search-albums")
            if searchingSpotify {
                CaricamentoVinile(titolo: "Ricerca su Spotify")
            }
            if let spotifyAlbums {
                if spotifyAlbums.isEmpty {
                    Text("Nessun album trovato su Spotify.").font(.subheadline).foregroundStyle(secondario)
                }
                ForEach(spotifyAlbums) { album in
                    NavigationLink {
                        VersioneSpotifyView(album: album, titoloDiscogs: title, scalettaDiscogs: tracks,
                                            carica: { try await tracceSpotify(album) }) {
                            collegaSpotify(album.url)
                        }
                        .alert("Sostituire il collegamento Spotify?", isPresented: Binding(
                            get: { spotifyReplacement != nil }, set: { if !$0 { spotifyReplacement = nil } }
                        )) {
                            Button("Sostituisci") {
                                if let spotifyReplacement { salva(spotifyReplacement.absoluteString, servizio: "Spotify") }
                            }
                            Button("Annulla", role: .cancel) {}
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(album.name).font(.headline).foregroundStyle(inchiostro)
                            Text(album.artist).font(.subheadline).foregroundStyle(secondario)
                            Group {
                                if let year = album.year { Text("\(year) · \(album.total_tracks) brani") }
                                else { Text("\(album.total_tracks) brani") }
                            }
                            .font(.footnote).foregroundStyle(secondario)
                        }
                        .frame(minHeight: 44, alignment: .leading)
                    }
                    .accessibilityIdentifier("spotify-candidate-\(album.id)")
                }
            }
        } header: {
            MarchioSpotify()
        }
        .listRowBackground(carta)
    }

    private func cercaSpotify() async {
        defer { searchingSpotify = false }
        do {
            #if DEBUG
            if spotifyFixture {
                let conteggio = fixtureTracks.count
                spotifyAlbums = [
                    .init(id: "FixtureSpotifyBase", name: title, artists: [.init(name: artist)],
                          release_date: "1963", total_tracks: conteggio),
                    .init(id: "FixtureSpotifyDeluxe", name: "\(title) (Deluxe)", artists: [.init(name: artist)],
                          release_date: "2025", total_tracks: conteggio + 1)
                ]
                return
            }
            #endif
            let token = try await tokenSpotify()
            let albums = try await spotify.albums(title: title, artist: artist, token: token)
            try Task.checkCancellation()
            spotifyAlbums = albums
        } catch {
            if error is CancellationError || Task.isCancelled || DiscogsOAuth.isCancelled(error) { return }
            let failure = error as? SpotifyCatalog.Failure ?? .invalidResponse
            if failure == .unauthorized { spotifyToken = nil }
            spotifyError = failure
        }
    }

    private func tracceSpotify(_ album: SpotifyCatalog.Album) async throws -> [SpotifyCatalog.Track] {
        #if DEBUG
        if spotifyFixture {
            let base = fixtureTracks
            return album.id == "FixtureSpotifyBase" ? base : base + [.init(name: "Bonus Take", explicit: false, duration_ms: 215_000)]
        }
        #endif
        do {
            let token = try await tokenSpotify()
            return try await spotify.tracks(album: album, token: token)
        } catch SpotifyCatalog.Failure.unauthorized {
            spotifyToken = nil
            throw SpotifyCatalog.Failure.unauthorized
        }
    }

    #if DEBUG
    private var fixtureTracks: [SpotifyCatalog.Track] {
        (tracks.isEmpty ? ["Chitlins Con Carne", "Midnight Blue"] : tracks)
            .map { .init(name: $0, explicit: false, duration_ms: 240_000) }
    }
    #endif

    private func tokenSpotify() async throws -> SpotifyCatalog.Token {
        if let spotifyToken, spotifyToken.isValid { return spotifyToken }
        guard let clientID = SpotifyCatalog.clientID else { throw SpotifyCatalog.Failure.invalidResponse }
        let login = try SpotifyCatalog.Login(clientID: clientID)
        let callback = try await browser.authenticate(using: login.authorizationURL,
                                                     callbackURLScheme: SpotifyCatalog.Login.callbackScheme,
                                                     preferredBrowserSession: .ephemeral)
        let token = try await spotify.token(for: login, callback: callback)
        try Task.checkCancellation()
        spotifyToken = token
        return token
    }

    private func collegaSpotify(_ url: URL) {
        let attuale = UserDefaults.standard.string(forKey: "listening.\(account).\(release).Spotify")
        if let attuale, attuale != url.absoluteString { spotifyReplacement = url }
        else { salva(url.absoluteString, servizio: "Spotify") }
    }

    private func salva(_ valore: String, servizio: String) {
        UserDefaults.standard.set(valore, forKey: "listening.\(account).\(release).\(servizio)")
        dismiss()
    }
}

private struct MarchioSpotify: View {
    var body: some View {
        Image("MarchioSpotify").resizable().scaledToFit().frame(width: 84)
            .padding(.vertical, 10)
            .accessibilityLabel("Spotify")
    }
}

private struct VersioneSpotifyView: View {
    let album: SpotifyCatalog.Album
    let titoloDiscogs: String
    let scalettaDiscogs: [String]
    let carica: () async throws -> [SpotifyCatalog.Track]
    let collega: () -> Void

    @State private var scalettaSpotify: [SpotifyCatalog.Track]?
    @State private var retry = 0
    @State private var errore: SpotifyCatalog.Failure?
    @State private var mostraErrore = false

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(album.name).font(.headline)
                    Text(album.artist).font(.subheadline).foregroundStyle(secondario)
                    if let year = album.year { Text(year).font(.footnote).foregroundStyle(secondario) }
                }
                LabeledContent("Scaletta Spotify", value: "\(album.total_tracks)")
                if !scalettaDiscogs.isEmpty {
                    LabeledContent("Scaletta Discogs", value: "\(scalettaDiscogs.count)")
                } else {
                    Text("Scaletta Discogs non disponibile.").font(.footnote).foregroundStyle(secondario)
                }
                if let scalettaSpotify, !scalettaDiscogs.isEmpty,
                   scalettaSpotify.map({ titoloNormalizzato($0.name) }) != scalettaDiscogs.map(titoloNormalizzato) {
                    Text("La scaletta Spotify è diversa da quella Discogs.")
                        .font(.subheadline).foregroundStyle(secondario)
                        .accessibilityIdentifier("spotify-variant-different")
                }
            } header: {
                MarchioSpotify()
            }
            .listRowBackground(carta)
            Section {
                Button("Collega questo album", action: collega)
                    .frame(minHeight: 44)
                    .disabled(scalettaSpotify?.isEmpty != false)
                    .accessibilityIdentifier("spotify-connect-album")
                Link("Apri in Spotify", destination: album.url)
                    .frame(minHeight: 44)
            }
            .listRowBackground(carta)
            Section("Scaletta Spotify") {
                if let scalettaSpotify {
                    if scalettaSpotify.isEmpty {
                        Text("Scaletta Spotify non disponibile.").foregroundStyle(secondario)
                    }
                    ForEach(Array(scalettaSpotify.enumerated()), id: \.offset) { _, brano in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(brano.name)
                            if brano.explicit {
                                Image(systemName: "e.square").foregroundStyle(secondario)
                                    .accessibilityLabel("Contenuto esplicito")
                            }
                            Spacer(minLength: 4)
                            if let millisecondi = brano.duration_ms, millisecondi > 0 {
                                Text(Duration.milliseconds(millisecondi).formatted(.time(pattern: .minuteSecond)))
                                    .font(.footnote).foregroundStyle(secondario).monospacedDigit()
                            }
                        }
                    }
                } else if errore != nil {
                    Button("Riprova") {
                        errore = nil
                        retry += 1
                    }
                        .frame(minHeight: 44)
                } else {
                    CaricamentoVinile(titolo: "Ricerca su Spotify")
                }
            }
            .listRowBackground(carta)
            if !scalettaDiscogs.isEmpty {
                Section("Scaletta Discogs") {
                    Text(titoloDiscogs).font(.headline)
                    ForEach(Array(scalettaDiscogs.enumerated()), id: \.offset) { _, titolo in Text(titolo) }
                }
                .listRowBackground(carta)
            }
        }
        .scrollContentBackground(.hidden)
        .background(carta.ignoresSafeArea())
        .foregroundStyle(inchiostro)
        .navigationTitle("Versione Spotify")
        .navigationBarTitleDisplayMode(.inline)
        .modifier(BarraNavigazioneCarta())
        .task(id: retry) {
            guard scalettaSpotify == nil else { return }
            do {
                let scaletta = try await carica()
                try Task.checkCancellation()
                scalettaSpotify = scaletta
            } catch {
                if Task.isCancelled { return }
                errore = error as? SpotifyCatalog.Failure ?? .invalidResponse
                mostraErrore = !(error is CancellationError) && !DiscogsOAuth.isCancelled(error)
            }
        }
        .alert("Spotify non disponibile", isPresented: $mostraErrore) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errore?.message ?? "Impossibile caricare i dati da Spotify. Riprova.")
        }
    }

    private func titoloNormalizzato(_ titolo: String) -> String {
        titolo.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ")
    }
}

private extension SpotifyCatalog.Failure {
    var message: LocalizedStringKey {
        switch self {
        case .accessDenied: "L’accesso a Spotify è riservato agli utenti autorizzati."
        case .rateLimited: "Spotify ha ricevuto troppe richieste. Riprova tra poco."
        case .unauthorized: "L’accesso a Spotify è scaduto. Accedi di nuovo."
        case .invalidResponse: "Impossibile caricare i dati da Spotify. Riprova."
        }
    }
}
