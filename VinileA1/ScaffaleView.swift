import SwiftUI

struct ScaffaleView: View {
    let dischi: [Disco]
    let indice: Int
    let scegli: (Int) -> Void
    let apri: () -> Void

    @Environment(\.accessibilityReduceMotion) private var riduci
    @GestureState private var trascinamento: CGFloat = 0

    private var indiciVisibili: [Int] {
        let prima = min(2, (dischi.count - 1) / 2)
        let dopo = min(2, dischi.count / 2)
        return (-prima...dopo).map { (indice + $0 + dischi.count) % dischi.count }
    }

    var body: some View {
        GeometryReader { geometry in
            let larghezza = geometry.size.width
            let lato = min(larghezza * 0.53, 200)
            ZStack {
                ForEach(indiciVisibili, id: \.self) { i in
                    let avanti = (i - indice + dischi.count) % dischi.count
                    let delta = avanti <= dischi.count / 2 ? avanti : avanti - dischi.count
                    let selezionata = delta == 0
                    Button {
                        if selezionata { apri() } else { scegli(i) }
                    } label: {
                        CopertinaScaffale(disco: dischi[i])
                            .frame(width: lato, height: lato)
                            .overlay { Rectangle().strokeBorder(inchiostro.opacity(0.13)) }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(dischi[i].title))
                    .accessibilityAddTraits(selezionata ? .isSelected : [])
                    .accessibilityHint(selezionata ? "Apre i dettagli dell’edizione" : "Centra la copertina")
                    .accessibilityIdentifier(selezionata ? "shelf-current-cover" : "shelf-cover-\(i)")
                    .scaleEffect(selezionata ? 1 : abs(delta) == 1 ? 0.84 : 0.72)
                    .rotation3DEffect(
                        .degrees(riduci ? 0 : Double(delta.signum()) * -42),
                        axis: (x: 0, y: 1, z: 0), perspective: 0.5
                    )
                    .offset(x: distanza(delta, lato: lato))
                    .zIndex(Double(3 - abs(delta)))
                }
            }
            .animation(riduci ? nil : .easeOut(duration: 0.22), value: indice)
            .offset(x: riduci ? 0 : trascinamento)
            .frame(width: larghezza, height: geometry.size.height)
            .contentShape(Rectangle())
            .clipped()
            .simultaneousGesture(scorri(lato: lato))
        }
        .aspectRatio(1.58, contentMode: .fit)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Scaffale")
        .accessibilityIdentifier("collection-shelf")
    }

    private func distanza(_ delta: Int, lato: CGFloat) -> CGFloat {
        switch abs(delta) {
        case 0: 0
        case 1: CGFloat(delta) * lato * 0.67
        default: CGFloat(delta.signum()) * lato * 1.02
        }
    }

    private func scorri(lato: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 14)
            .updating($trascinamento) { value, offset, _ in
                let movimento = value.translation
                if dischi.count > 1, abs(movimento.width) > abs(movimento.height) {
                    offset = max(-lato / 3, min(lato / 3, movimento.width))
                }
            }
            .onEnded { value in
                let movimento = value.translation
                guard dischi.count > 1, abs(movimento.width) > max(28, abs(movimento.height)) else { return }
                let accelerazione = abs(value.predictedEndTranslation.width) / lato
                let passi = accelerazione > 1.6 ? min(2, dischi.count - 1) : 1
                scegli(indice + (movimento.width < 0 ? passi : -passi))
            }
    }
}

struct CopertinaScaffale: View {
    let disco: Disco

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
            if let image = phase.image { copertina(image) }
            else {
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

    private func copertina(_ image: Image) -> some View {
        image.resizable().scaledToFit()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(carta)
            .accessibilityHidden(true)
    }
}
