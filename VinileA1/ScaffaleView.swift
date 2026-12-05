import SwiftUI

struct ScaffaleView: View {
    let dischi: [Disco]
    let indice: Int
    let compatto: Bool
    let scegli: (Int) -> Void
    let apri: () -> Void

    @Environment(\.accessibilityReduceMotion) private var riduci
    @GestureState private var gestoAttivo = false
    @Namespace private var buste
    @State private var anteprima: CGFloat?
    @State private var mostraCopertine = false

    private var posizione: CGFloat { limita(anteprima ?? CGFloat(indice)) }
    private var inPrimoPiano: Int { Int(posizione.rounded()) }
    private var aperto: Bool { mostraCopertine || dischi.count == 1 }
    private var animazione: Animation? { riduci ? nil : .easeInOut(duration: 0.30) }

    var body: some View {
        VStack(spacing: 0) {
            if compatto {
                scena.frame(height: 146)
            } else {
                scena.aspectRatio(1.48, contentMode: .fit)
            }
            HStack {
                if dischi.count > 1 {
                    Button {
                        cambiaVista(aperta: !aperto, indice: indice)
                    } label: {
                        Label(aperto ? "Mostra i dorsi" : "Sfoglia le copertine",
                              systemImage: aperto ? "arrow.left.to.line" : "arrow.left.and.right")
                            .font(.subheadline)
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(ciliegia)
                    .accessibilityIdentifier("shelf-fan-toggle")
                }
                Spacer()
                Text("\(inPrimoPiano + 1) / \(dischi.count)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(secondario)
                    .accessibilityLabel("Copia \(inPrimoPiano + 1) di \(dischi.count)")
                    .accessibilityIdentifier("shelf-position")
            }
        }
        .onChange(of: gestoAttivo) { _, attivo in
            if !attivo, anteprima != nil { withAnimation(animazione) { anteprima = nil } }
        }
        .onChange(of: dischi.count) { _, _ in anteprima = nil }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Scaffale")
        .accessibilityIdentifier("collection-shelf")
    }

    private var scena: some View {
        GeometryReader { geometry in
            let larghezza = geometry.size.width
            let altezza = geometry.size.height
            let lato = min(altezza - 14, larghezza * 0.51, 216)
            let numeroDorsi = min(dischi.count, max(2, Int(larghezza / 12)))
            let ampiezzaDorsi = min(larghezza, CGFloat(numeroDorsi) * 28)
            Group {
                if aperto {
                    ventaglio(lato: max(1, lato), larghezza: larghezza)
                } else {
                    dorsi(numero: numeroDorsi, ampiezza: ampiezzaDorsi,
                          larghezza: larghezza, altezza: max(1, altezza - 22))
                }
            }
            .frame(width: larghezza, height: altezza)
            .clipped()
            .contentShape(Rectangle())
            .highPriorityGesture(MagnifyGesture(minimumScaleDelta: 0.03).onEnded { value in
                guard dischi.count > 1 else { return }
                if aperto, value.magnification < 0.88 {
                    cambiaVista(aperta: false, indice: indice)
                } else if !aperto, value.magnification > 1.12 {
                    let x = value.startAnchor.x * larghezza
                    let i = indiceDorso(x: x, larghezza: larghezza, ampiezza: ampiezzaDorsi, numero: numeroDorsi)
                    cambiaVista(aperta: true, indice: i)
                }
            })
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("shelf-scene")
        }
    }

    private func ventaglio(lato: CGFloat, larghezza: CGFloat) -> some View {
        let centro = riduci ? CGFloat(inPrimoPiano) : posizione
        let apertura = max(lato * 0.55, larghezza * 0.21)
        return ZStack {
            ForEach(max(0, inPrimoPiano - 3)..<min(dischi.count, inPrimoPiano + 4), id: \.self) { i in
                busta(i, distanza: CGFloat(i) - centro, lato: lato, apertura: apertura)
                    .matchedGeometryEffect(id: i, in: buste, properties: .frame)
            }
        }
        .animation(animazione, value: indice)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .simultaneousGesture(scorri(passo: lato * 0.54))
    }

    private func busta(_ i: Int, distanza: CGFloat, lato: CGFloat, apertura: CGFloat) -> some View {
        let selezionata = i == inPrimoPiano
        let profondita = abs(distanza)
        let direzione: CGFloat = distanza < 0 ? -1 : 1
        let scala = 1 - min(profondita, 3) * 0.048
        let daCentro = min(profondita, 1)
        let spazio = apertura * daCentro + apertura * 0.68 * max(0, profondita - 1)
        let angolo = Double(direzione * (53 * daCentro + 6 * min(2, max(0, profondita - 1))))
        return CopertinaScaffale(disco: dischi[i])
            .frame(width: lato, height: lato)
            .overlay(alignment: .leading) {
                Rectangle().fill(inchiostro.opacity(0.20)).frame(width: 2)
            }
            .overlay { Rectangle().strokeBorder(inchiostro.opacity(0.17)) }
            .shadow(color: .black.opacity(0.14), radius: 5, x: 1, y: 3)
            .contentShape(Rectangle())
            .onTapGesture { toccaBusta(i) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(dischi[i].title))
            .accessibilityAddTraits(selezionata ? [.isButton, .isSelected] : .isButton)
            .accessibilityHint(selezionata ? "Apre i dettagli dell’edizione" : "Centra la copertina")
            .accessibilityIdentifier(selezionata ? "shelf-current-cover" : "shelf-cover-\(i)")
            .accessibilityAction { toccaBusta(i) }
            .accessibilityHidden(profondita > 2)
            .scaleEffect(scala)
            .rotation3DEffect(.degrees(riduci ? 0 : -angolo), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
            .offset(x: direzione * spazio)
            .zIndex(-Double(profondita))
    }

    private func toccaBusta(_ i: Int) {
        guard !gestoAttivo, anteprima == nil else { return }
        if i == indice { apri() } else { centra(CGFloat(i)) }
    }

    private func dorsi(numero: Int, ampiezza: CGFloat, larghezza: CGFloat, altezza: CGFloat) -> some View {
        let selezionato = campione(per: inPrimoPiano, numero: numero)
        let confermato = campione(per: indice, numero: numero)
        let margine: CGFloat = 1
        let larghezzaMedia = max(1, (ampiezza - CGFloat(numero - 1) * margine) / CGFloat(numero))

        return HStack(alignment: .bottom, spacing: margine) {
            ForEach(0..<numero, id: \.self) { campione in
                let i = campione == confermato ? indice : indiceCampione(campione, numero: numero)
                let attivo = campione == selezionato
                DorsoScaffale(disco: dischi[i])
                    .frame(width: larghezzaMedia, height: altezza - (attivo ? 0 : 4))
                    .overlay { Rectangle().strokeBorder(ciliegia, lineWidth: attivo ? 2 : 0) }
                    .matchedGeometryEffect(id: i, in: buste, properties: .frame)
                    .offset(y: attivo ? -3 : 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .simultaneousGesture(scorriDorsi(larghezza: larghezza, ampiezza: ampiezza))
        .simultaneousGesture(SpatialTapGesture().onEnded { value in
            let i = indiceDorso(x: value.location.x, larghezza: larghezza, ampiezza: ampiezza, numero: numero)
            cambiaVista(aperta: true, indice: i)
        })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Scorri la collezione")
        .accessibilityValue(Text("Copia \(inPrimoPiano + 1) di \(dischi.count)"))
        .accessibilityIdentifier("shelf-spines")
        .accessibilityAdjustableAction { direzione in
            switch direzione {
            case .increment: centra(CGFloat(indice + 1))
            case .decrement: centra(CGFloat(indice - 1))
            @unknown default: break
            }
        }
    }

    private func scorri(passo: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .updating($gestoAttivo) { value, attivo, _ in
                attivo = abs(value.translation.width) > abs(value.translation.height)
            }
            .onChanged { value in
                guard dischi.count > 1, abs(value.translation.width) > abs(value.translation.height) else { return }
                anteprima = limita(CGFloat(indice) - value.translation.width / passo)
            }
            .onEnded { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                let slancio = (value.predictedEndTranslation.width - value.translation.width) / passo
                centra(CGFloat(indice) - value.translation.width / passo - max(-4, min(4, slancio * 0.36)))
            }
    }

    private func scorriDorsi(larghezza: CGFloat, ampiezza: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .updating($gestoAttivo) { value, attivo, _ in
                attivo = abs(value.translation.width) > abs(value.translation.height)
            }
            .onChanged { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                anteprima = posizioneDorso(x: value.location.x, larghezza: larghezza, ampiezza: ampiezza)
            }
            .onEnded { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                centra(posizioneDorso(x: value.location.x, larghezza: larghezza, ampiezza: ampiezza))
            }
    }

    private func posizioneDorso(x: CGFloat, larghezza: CGFloat, ampiezza: CGFloat) -> CGFloat {
        let margine = (larghezza - ampiezza) / 2
        let estremi = min(8, ampiezza / 4)
        return limita((x - margine - estremi) / max(1, ampiezza - estremi * 2) * CGFloat(dischi.count - 1))
    }

    private func campione(per i: Int, numero: Int) -> Int {
        Int((CGFloat(i) / CGFloat(max(1, dischi.count - 1)) * CGFloat(numero - 1)).rounded())
    }

    private func indiceCampione(_ i: Int, numero: Int) -> Int {
        Int((CGFloat(i) / CGFloat(max(1, numero - 1)) * CGFloat(dischi.count - 1)).rounded())
    }

    private func indiceDorso(x: CGFloat, larghezza: CGFloat, ampiezza: CGFloat, numero: Int) -> Int {
        let posizione = Int(posizioneDorso(x: x, larghezza: larghezza, ampiezza: ampiezza).rounded())
        let dorso = campione(per: posizione, numero: numero)
        if dorso == campione(per: indice, numero: numero) { return indice }
        return indiceCampione(dorso, numero: numero)
    }

    private func limita(_ posizione: CGFloat) -> CGFloat {
        max(0, min(CGFloat(dischi.count - 1), posizione))
    }

    private func centra(_ posizione: CGFloat) {
        anteprima = nil
        scegli(Int(limita(posizione).rounded()))
    }

    private func cambiaVista(aperta: Bool, indice: Int) {
        centra(CGFloat(indice))
        withAnimation(animazione) { mostraCopertine = aperta }
    }
}

private struct DorsoScaffale: View {
    let disco: Disco

    private static let carte: [Color] = [
        Color(red: 0.25, green: 0.23, blue: 0.22),
        Color(red: 0.52, green: 0.19, blue: 0.16),
        Color(red: 0.70, green: 0.63, blue: 0.47),
        Color(red: 0.56, green: 0.51, blue: 0.44),
        Color(red: 0.23, green: 0.32, blue: 0.36),
        Color(red: 0.46, green: 0.35, blue: 0.29),
        Color(red: 0.24, green: 0.30, blue: 0.25)
    ]

    var body: some View {
        GeometryReader { geometry in
            let variante = UInt(bitPattern: disco.instanceID ?? disco.id) % UInt(Self.carte.count)
            ZStack {
                Self.carte[Int(variante)]
                CopertinaScaffale(disco: disco, dorso: true)
                LinearGradient(colors: [.white.opacity(0.15), .clear, .black.opacity(0.45)],
                               startPoint: .leading, endPoint: .trailing)
                Text(disco.title)
                    .font(.system(size: 7, weight: .semibold))
                    .lineLimit(1)
                    .frame(width: max(1, geometry.size.height - 16), alignment: .leading)
                    .rotationEffect(.degrees(-90))
                    .foregroundStyle(.white.opacity(0.90))
                    .shadow(color: .black, radius: 1)
                    .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 1))
        }
        .accessibilityHidden(true)
    }
}

struct CopertinaScaffale: View {
    let disco: Disco
    var dorso = false

    var body: some View {
        #if DEBUG
        if let file = Bundle.main.url(forResource: String(disco.id), withExtension: "jpg", subdirectory: "Covers"),
           let image = UIImage(contentsOfFile: file.path) {
            copertina(Image(uiImage: image))
        } else {
            remota
        }
        #else
        remota
        #endif
    }

    private var remota: some View {
        AsyncImage(url: URL(string: disco.cover).flatMap { $0.scheme == "https" ? $0 : nil }) { phase in
            if let image = phase.image {
                copertina(image)
            } else if dorso {
                Color.clear
            } else {
                Rectangle().fill(inchiostro.opacity(0.06))
                    .overlay(alignment: .bottomLeading) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(disco.title).font(.system(.headline, design: .serif))
                            Text(disco.artist).font(.caption).foregroundStyle(secondario)
                        }
                        .lineLimit(3)
                        .padding(12)
                    }
                    .background(carta)
            }
        }
        .clipped()
    }

    @ViewBuilder private func copertina(_ image: Image) -> some View {
        if dorso {
            GeometryReader { geometry in
                image.resizable().scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height, alignment: .leading)
                    .clipped()
            }
            .accessibilityHidden(true)
        } else {
            image.resizable().scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(carta)
                .accessibilityHidden(true)
        }
    }
}
