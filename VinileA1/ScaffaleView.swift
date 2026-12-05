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
    @State private var giro: CGFloat?
    @State private var mostraCopertine = false

    private var posizione: CGFloat { anteprima ?? posizioneFissa }
    private var posizioneFissa: CGFloat { giro ?? CGFloat(indice) }
    private var circolare: Bool { dischi.count > CilindroScaffale.capacita }
    private var inPrimoPiano: Int { indiceVisibile(posizione) }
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
                        cambiaVista(aperta: !aperto, posizione: posizioneFissa)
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
        .onChange(of: indice) { _, nuovo in
            if indiceVisibile(posizioneFissa) != nuovo { giro = nil }
        }
        .onChange(of: dischi.count) { _, _ in
            anteprima = nil
            giro = nil
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Scaffale")
        .accessibilityIdentifier("collection-shelf")
    }

    private var scena: some View {
        GeometryReader { geometry in
            let spazio = geometry.size
            let cilindro = CilindroScaffale(larghezza: spazio.width, riduci: riduci)
            let lato = max(1, min(spazio.height - 20, spazio.width * 0.53, 216))

            ScenaScaffale(dischi: dischi, posizione: posizione, apertura: aperto ? 1 : 0,
                          presentaCopertine: aperto, circolare: circolare,
                          spazio: spazio, lato: lato, cilindro: cilindro, tocca: toccaBusta)
                .animation(animazione, value: indice)
                .accessibilityHidden(!aperto)
                .overlay {
                    if !aperto { esploraDorsi(cilindro: cilindro) }
                }
                .clipped()
                .contentShape(Rectangle())
                .simultaneousGesture(scorri(passo: max(42, lato * 0.52)), including: aperto ? .all : .subviews)
                .highPriorityGesture(MagnifyGesture(minimumScaleDelta: 0.03).onEnded { value in
                    guard dischi.count > 1 else { return }
                    if aperto, value.magnification < 0.88 {
                        cambiaVista(aperta: false, posizione: posizioneFissa)
                    } else if !aperto, value.magnification > 1.12 {
                        apriDorso(x: (value.startAnchor.x - 0.5) * spazio.width, cilindro: cilindro)
                    }
                })
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("shelf-scene")
        }
    }

    private func toccaBusta(_ slot: Int) {
        guard !gestoAttivo, anteprima == nil else { return }
        if indiceVisibile(CGFloat(slot)) == indice { apri() }
        else { centra(CGFloat(slot)) }
    }

    private func esploraDorsi(cilindro: CilindroScaffale) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .simultaneousGesture(scorri(passo: cilindro.passoDorso))
            .simultaneousGesture(SpatialTapGesture().onEnded { value in
                apriDorso(x: value.location.x - cilindro.larghezza / 2, cilindro: cilindro)
            })
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Scorri la collezione")
            .accessibilityValue(Text("Copia \(inPrimoPiano + 1) di \(dischi.count)"))
            .accessibilityIdentifier("shelf-spines")
            .accessibilityAdjustableAction { direzione in
                switch direzione {
                case .increment: centra(posizioneFissa + 1)
                case .decrement: centra(posizioneFissa - 1)
                @unknown default: break
                }
            }
    }

    private func apriDorso(x: CGFloat, cilindro: CilindroScaffale) {
        let centro = posizioneFissa
        let posti = cilindro.posti(intornoA: centro, quantita: dischi.count, circolare: circolare)
        let visibili = posti.filter { cilindro.visibilita(delta: CGFloat($0) - centro) > 0.35 }
        guard let scelto = visibili.min(by: {
            abs(cilindro.ascissa(delta: CGFloat($0) - centro) - x) <
            abs(cilindro.ascissa(delta: CGFloat($1) - centro) - x)
        }) else { return }
        cambiaVista(aperta: true, posizione: CGFloat(scelto))
    }

    private func scorri(passo: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .updating($gestoAttivo) { value, attivo, _ in
                attivo = abs(value.translation.width) > abs(value.translation.height)
            }
            .onChanged { value in
                guard dischi.count > 1, abs(value.translation.width) > abs(value.translation.height) else { return }
                anteprima = limita(posizioneFissa - value.translation.width / passo)
            }
            .onEnded { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                let slancio = (value.predictedEndTranslation.width - value.translation.width) / passo
                centra(posizioneFissa - value.translation.width / passo - max(-4, min(4, slancio * 0.36)))
            }
    }

    private func limita(_ posizione: CGFloat) -> CGFloat {
        circolare ? posizione : posizione.clamped(to: 0...CGFloat(max(0, dischi.count - 1)))
    }

    private func indiceVisibile(_ posizione: CGFloat) -> Int {
        let slot = Int(limita(posizione).rounded())
        return circolare ? slot.indiceCircolare(quantita: dischi.count) : slot
    }

    private func centra(_ posizione: CGFloat) {
        let slot = limita(posizione).rounded()
        anteprima = nil
        giro = slot
        scegli(indiceVisibile(slot))
    }

    private func cambiaVista(aperta: Bool, posizione: CGFloat) {
        withAnimation(animazione) {
            centra(posizione)
            mostraCopertine = aperta
        }
    }
}

private struct CilindroScaffale {
    private static let passoMinimo: CGFloat = 0.082
    private static let arcoVisibile: CGFloat = 1.24
    static var capacita: Int { Int(ceil(2 * arcoVisibile / passoMinimo)) }

    let larghezza: CGFloat
    let riduci: Bool

    var raggio: CGFloat { max(1, larghezza * 0.69) }
    var camera: CGFloat { max(1, larghezza * 0.79) }
    var passoAngolare: CGFloat { (20 / raggio).clamped(to: Self.passoMinimo...0.22) }
    var passoDorso: CGFloat { raggio * passoAngolare }
    var spessore: CGFloat { max(1, min(14, passoDorso * 0.68)) }

    func posti(intornoA posizione: CGFloat, quantita: Int, circolare: Bool) -> Range<Int> {
        let margine = Int(ceil(Self.arcoVisibile / passoAngolare)) + 1
        let centro = Int(posizione.rounded())
        if circolare { return (centro - margine)..<(centro + margine + 1) }
        return max(0, centro - margine)..<min(quantita, centro + margine + 1)
    }

    func ascissa(delta: CGFloat) -> CGFloat {
        if riduci { return delta * passoDorso }
        let angolo = delta * passoAngolare
        return sin(angolo) * raggio / (1 + raggio * (1 - cos(angolo)) / camera)
    }

    func visibilita(delta: CGFloat) -> CGFloat {
        if riduci { return abs(ascissa(delta: delta)) < larghezza / 2 ? 1 : 0 }
        return ((Self.arcoVisibile - abs(delta * passoAngolare)) / 0.19).clamped(to: 0...1)
    }
}

private extension Int {
    func indiceCircolare(quantita: Int) -> Int {
        let resto = self % quantita
        return resto < 0 ? resto + quantita : resto
    }
}

private struct ScenaScaffale: View, Animatable {
    let dischi: [Disco]
    var posizione: CGFloat
    var apertura: CGFloat
    let presentaCopertine: Bool
    let circolare: Bool
    let spazio: CGSize
    let lato: CGFloat
    let cilindro: CilindroScaffale
    let tocca: (Int) -> Void

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(posizione, apertura) }
        set {
            posizione = newValue.first
            apertura = newValue.second
        }
    }

    var body: some View {
        ZStack {
            ForEach(cilindro.posti(intornoA: posizione, quantita: dischi.count, circolare: circolare), id: \.self) { slot in
                let i = circolare ? slot.indiceCircolare(quantita: dischi.count) : slot
                let delta = CGFloat(slot) - posizione
                let proiezione = proietta(delta: delta)
                busta(i, slot: slot, delta: delta, proiezione: proiezione)
                    .zIndex(proiezione.ordine)
            }
        }
        .frame(width: spazio.width, height: spazio.height)
    }

    private func busta(_ i: Int, slot: Int, delta: CGFloat, proiezione: PosizioneBusta) -> some View {
        let vicina = abs(delta) < 4.5
        let selezionata = slot == Int(posizione.rounded())
        let puoScegliere = presentaCopertine && abs(delta) <= 2.5
        return ZStack {
            if proiezione.dorso > 0.01 {
                DorsoScaffale(disco: dischi[i])
                    .frame(width: cilindro.spessore, height: lato - CGFloat(i % 3))
                    .overlay { Color.black.opacity(proiezione.ombraDorso) }
                    .overlay {
                        if selezionata {
                            Rectangle().strokeBorder(ciliegia, lineWidth: 1)
                        }
                    }
                    .scaleEffect(x: proiezione.scalaDorso, y: 1)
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
                    .onTapGesture { tocca(slot) }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(dischi[i].title))
                    .accessibilityAddTraits(selezionata ? [.isButton, .isSelected] : .isButton)
                    .accessibilityHint(selezionata ? "Apre i dettagli dell’edizione" : "Centra la copertina")
                    .accessibilityIdentifier(selezionata ? "shelf-current-cover" : "shelf-cover-\(i)")
                    .accessibilityAction { tocca(slot) }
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

    private func proietta(delta: CGFloat) -> PosizioneBusta {
        let angoloChiuso = delta * cilindro.passoAngolare
        let raggioAperto = max(1, spazio.width * 0.57)
        let passo = min(0.53, lato * 0.62 / raggioAperto)
        let angoloAperto = (delta * passo).clamped(to: -1.50...1.50)
        let p = apertura.clamped(to: 0...1)
        let arco = angoloChiuso + (angoloAperto - angoloChiuso) * p
        let raggio = cilindro.raggio + (raggioAperto - cilindro.raggio) * p
        let camera = cilindro.camera + (spazio.width * 1.50 - cilindro.camera) * p
        let profondita = raggio * (1 - cos(arco))
        let scala = 1 / (1 + profondita / max(1, camera))
        let verso: CGFloat = delta < 0 ? 1 : -1
        let angoloFaccia = verso * (min(1, abs(delta)) * 0.93 + min(2, max(0, abs(delta) - 1)) * 0.10)
        let piega = verso * CGFloat.pi / 2
        let rotazione = piega + (angoloFaccia - piega) * p
        let pesoDorsi = cilindro.visibilita(delta: delta) * max(0, 1 - p * 1.85)
        let pesoFacce = min(1, p * 2.3) * min(1, max(0, 4 - abs(delta)))

        if cilindro.riduci {
            let x = p == 0 ? cilindro.ascissa(delta: delta) : delta * lato * 0.50
            return PosizioneBusta(x: x, y: 0, scala: 1, rotazione: 0, cerniera: .center,
                                  ordine: -Double(abs(delta)), dorso: pesoDorsi, copertina: pesoFacce,
                                  scalaDorso: 1, ombraDorso: 0)
        }

        let prima = min(3, posizione)
        let dopo = min(3, max(0, CGFloat(dischi.count - 1) - posizione))
        let centro = circolare ? 0 : (prima - dopo) / 3 * min(spazio.width * 0.16, lato * 0.43)
        let x = sin(arco) * raggio * scala + centro * p
        let y = -profondita * 0.16 * scala
        let cerniera = UnitPoint(x: 0.5 - delta.clamped(to: -1...1) * 0.38, y: 0.5)
        let scalaDorso = max(0.28, cos(arco))
        return PosizioneBusta(x: x, y: y, scala: scala, rotazione: Double(rotazione),
                              cerniera: cerniera, ordine: -Double(profondita) - Double(abs(delta)) * 0.01,
                              dorso: pesoDorsi, copertina: pesoFacce, scalaDorso: scalaDorso,
                              ombraDorso: (1 - scalaDorso) * 0.32)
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
    let scalaDorso: CGFloat
    let ombraDorso: CGFloat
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
                LinearGradient(colors: [.white.opacity(0.12), .clear, .black.opacity(0.25)],
                               startPoint: .leading, endPoint: .trailing)
                Text(disco.title)
                    .font(.system(size: 7, weight: .medium))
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
