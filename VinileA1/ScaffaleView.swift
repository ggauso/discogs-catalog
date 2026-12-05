import SwiftUI

struct ScaffaleView: View {
    let dischi: [Disco]
    let indice: Int
    let compatto: Bool
    let scegli: (Int) -> Void
    let apri: () -> Void

    @Environment(\.accessibilityReduceMotion) private var riduci
    @GestureState private var gestoAttivo = false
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
            let spazio = geometry.size
            let numeroDorsi = min(dischi.count, max(2, min(29, Int(spazio.width / 13))))
            let ampiezzaDorsi = min(spazio.width, CGFloat(numeroDorsi) * 28)
            let slotCorrente = campione(per: indice, numero: numeroDorsi)
            let campioni = (0..<numeroDorsi).map { slot in
                slot == slotCorrente ? indice : indiceCampione(slot, numero: numeroDorsi)
            }
            let lato = max(1, min(spazio.height - 20, spazio.width * 0.53, 216))

            ScenaScaffale(dischi: dischi, posizione: posizione, apertura: aperto ? 1 : 0,
                          presentaCopertine: aperto, campioni: campioni,
                          spazio: spazio, lato: lato, ampiezza: ampiezzaDorsi,
                          riduci: riduci, tocca: toccaBusta)
                .animation(animazione, value: indice)
                .accessibilityHidden(!aperto)
                .overlay {
                    if !aperto {
                        esploraDorsi(larghezza: spazio.width, ampiezza: ampiezzaDorsi, numero: numeroDorsi)
                    }
                }
                .clipped()
                .contentShape(Rectangle())
                .simultaneousGesture(scorri(passo: max(42, lato * 0.52)), including: aperto ? .all : .subviews)
                .highPriorityGesture(MagnifyGesture(minimumScaleDelta: 0.03).onEnded { value in
                    guard dischi.count > 1 else { return }
                    if aperto, value.magnification < 0.88 {
                        cambiaVista(aperta: false, indice: indice)
                    } else if !aperto, value.magnification > 1.12 {
                        let x = value.startAnchor.x * spazio.width
                        let i = indiceDorso(x: x, larghezza: spazio.width, ampiezza: ampiezzaDorsi, numero: numeroDorsi)
                        cambiaVista(aperta: true, indice: i)
                    }
                })
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("shelf-scene")
        }
    }

    private func toccaBusta(_ i: Int) {
        guard !gestoAttivo, anteprima == nil else { return }
        if i == indice { apri() } else { centra(CGFloat(i)) }
    }

    private func esploraDorsi(larghezza: CGFloat, ampiezza: CGFloat, numero: Int) -> some View {
        Color.clear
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
        withAnimation(animazione) {
            centra(CGFloat(indice))
            mostraCopertine = aperta
        }
    }
}

private struct ScenaScaffale: View, Animatable {
    let dischi: [Disco]
    var posizione: CGFloat
    var apertura: CGFloat
    let presentaCopertine: Bool
    let campioni: [Int]
    let spazio: CGSize
    let lato: CGFloat
    let ampiezza: CGFloat
    let riduci: Bool
    let tocca: (Int) -> Void

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(posizione, apertura) }
        set {
            posizione = newValue.first
            apertura = newValue.second
        }
    }

    private var indice: Int { Int(posizione.rounded()).clamped(to: 0...max(0, dischi.count - 1)) }
    private var visibili: [Int] {
        let vicini = max(0, indice - 4)..<min(dischi.count, indice + 5)
        return Array(Set(campioni).union(vicini)).sorted()
    }

    var body: some View {
        ZStack {
            ForEach(visibili, id: \.self) { i in
                let delta = CGFloat(i) - posizione
                let slot = campioni.firstIndex(of: i)
                let proiezione = proietta(i: i, delta: delta, slot: slot)
                busta(i, delta: delta, slot: slot, proiezione: proiezione)
                    .zIndex(proiezione.ordine)
            }
        }
        .frame(width: spazio.width, height: spazio.height)
    }

    private func busta(_ i: Int, delta: CGFloat, slot: Int?, proiezione: PosizioneBusta) -> some View {
        let vicina = abs(delta) < 4.5
        let selezionata = i == indice
        let puoScegliere = presentaCopertine && abs(delta) <= 2.5
        let larghezzaDorso = max(1, ampiezza / CGFloat(max(1, campioni.count)) - 1)
        let focusDorso = slot == slotSelezionato
        return ZStack {
            if let slot, proiezione.dorso > 0.01 {
                DorsoScaffale(disco: dischi[i])
                    .frame(width: larghezzaDorso, height: lato - CGFloat(slot % 3))
                    .overlay {
                        if focusDorso {
                            Rectangle().strokeBorder(ciliegia, lineWidth: 1.5)
                        }
                    }
                    .opacity(proiezione.dorso)
            }
            if vicina, presentaCopertine || apertura > 0.01 {
                CopertinaScaffale(disco: dischi[i])
                    .frame(width: lato, height: lato)
                    .overlay { Rectangle().strokeBorder(inchiostro.opacity(0.20)) }
                    .overlay(alignment: .leading) {
                        Rectangle().fill(inchiostro.opacity(0.23)).frame(width: 2)
                    }
                    .shadow(color: .black.opacity(0.15), radius: 5, x: 1, y: 3)
                    .contentShape(Rectangle())
                    .onTapGesture { tocca(i) }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(dischi[i].title))
                    .accessibilityAddTraits(selezionata ? [.isButton, .isSelected] : .isButton)
                    .accessibilityHint(selezionata ? "Apre i dettagli dell’edizione" : "Centra la copertina")
                    .accessibilityIdentifier(selezionata ? "shelf-current-cover" : "shelf-cover-\(i)")
                    .accessibilityAction { tocca(i) }
                    .accessibilityHidden(!puoScegliere)
                    .allowsHitTesting(puoScegliere)
                    .rotation3DEffect(.radians(proiezione.rotazione), axis: (x: 0, y: 1, z: 0),
                                      anchor: proiezione.cerniera, perspective: 0.19)
                    .opacity(proiezione.copertina)
            }
        }
        .frame(width: lato, height: lato)
        .scaleEffect(proiezione.scala)
        .offset(x: proiezione.x, y: proiezione.y)
    }

    private var slotSelezionato: Int {
        let frazione = posizione / CGFloat(max(1, dischi.count - 1))
        return Int((frazione * CGFloat(max(0, campioni.count - 1))).rounded())
    }

    private func proietta(i: Int, delta: CGFloat, slot: Int?) -> PosizioneBusta {
        let ampiezzaVisibile = max(1, ampiezza - ampiezza / CGFloat(max(1, campioni.count)))
        let arcoCompatto = CGFloat.pi * 0.35
        let frazione = CGFloat(slot ?? slotVicino(a: i)) / CGFloat(max(1, campioni.count - 1))
        let angoloChiuso = asin((frazione * 2 - 1) * sin(arcoCompatto))
        let camera = max(1, spazio.width * 1.50)
        let semilarghezza = ampiezzaVisibile / 2
        let raggioChiuso = semilarghezza / (sin(arcoCompatto) - semilarghezza * (1 - cos(arcoCompatto)) / camera)
        let raggioAperto = max(1, spazio.width * 0.57)
        let passo = min(0.53, lato * 0.62 / raggioAperto)
        let angoloAperto = (delta * passo).clamped(to: -1.50...1.50)
        let p = apertura.clamped(to: 0...1)
        let arco = angoloChiuso + (angoloAperto - angoloChiuso) * p
        let raggio = raggioChiuso + (raggioAperto - raggioChiuso) * p
        let profondita = raggio * (1 - cos(arco))
        let scala = 1 / (1 + profondita / camera)
        let verso: CGFloat = delta < 0 ? 1 : -1
        let angoloFaccia = verso * (min(1, abs(delta)) * 0.93 + min(2, max(0, abs(delta) - 1)) * 0.10)
        let piega = verso * CGFloat.pi / 2
        let rotazione = piega + (angoloFaccia - piega) * p
        let pesoDorsi = slot == nil ? 0 : max(0, 1 - p * 1.85)
        let pesoFacce = min(1, p * 2.3) * min(1, max(0, 4 - abs(delta)))

        if riduci {
            let x = p == 0 ? (frazione - 0.5) * ampiezzaVisibile : delta * lato * 0.50
            return PosizioneBusta(x: x, y: 0, scala: 1, rotazione: 0, cerniera: .center,
                                  ordine: -Double(abs(delta)), dorso: pesoDorsi, copertina: pesoFacce)
        }

        // Every sleeve uses the same cylindrical axis. Moving around it changes
        // horizontal position, camera distance and apparent height together.
        let prima = min(3, posizione)
        let dopo = min(3, max(0, CGFloat(dischi.count - 1) - posizione))
        let centro = (prima - dopo) / 3 * min(spazio.width * 0.16, lato * 0.43)
        let x = sin(arco) * raggio * scala + centro * p
        let y = -profondita * 0.16 * scala
        let cerniera = UnitPoint(x: 0.5 - delta.clamped(to: -1...1) * 0.38, y: 0.5)
        return PosizioneBusta(x: x, y: y, scala: scala, rotazione: Double(rotazione),
                              cerniera: cerniera, ordine: -Double(profondita) - Double(abs(delta)) * 0.01,
                              dorso: pesoDorsi, copertina: pesoFacce)
    }

    private func slotVicino(a i: Int) -> Int {
        let frazione = CGFloat(i) / CGFloat(max(1, dischi.count - 1))
        return Int((frazione * CGFloat(max(0, campioni.count - 1))).rounded())
    }
}

private struct PosizioneBusta {
    let x: CGFloat
    let y: CGFloat
    let scala: CGFloat
    let rotazione: Double
    let cerniera: UnitPoint
    let ordine: Double
    let dorso: CGFloat
    let copertina: CGFloat
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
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
