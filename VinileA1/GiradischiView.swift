import SceneKit
import SwiftUI

struct GiradischiView: UIViewRepresentable {
    let disco: Disco
    let riduci: Bool

    func makeCoordinator() -> Giradischi { Giradischi() }

    func makeUIView(context: Context) -> SCNView { context.coordinator.view }

    func updateUIView(_ view: SCNView, context: Context) {
        context.coordinator.metti(disco, riduci: riduci)
    }

    static func dismantleUIView(_ view: SCNView, coordinator: Giradischi) {
        coordinator.stop()
    }
}

@MainActor
final class Giradischi {
    let view = SCNView()
    private let superficie = SCNMaterial()
    private var braccio: SCNNode?
    private var copertina: Task<Void, Never>?
    private var discoKey: Int?
    private var movimentoRidotto: Bool?

    init() {
        let scene = SCNScene()
        view.scene = scene
        view.isOpaque = false
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X

        if let file = Bundle.main.url(forResource: "Giradischi", withExtension: "usdz"),
           let model = try? SCNScene(url: file) {
            let assembly = model.rootNode.clone()
            scene.rootNode.addChildNode(assembly)
            braccio = assembly.childNode(withName: "Braccio", recursively: true)
            if let anchor = assembly.childNode(withName: "Etichetta", recursively: true) {
                let plane = SCNPlane(width: 0.70, height: 0.70)
                superficie.lightingModel = .constant
                superficie.blendMode = .alpha
                plane.materials = [superficie]
                let label = SCNNode(geometry: plane)
                label.position = anchor.worldPosition
                label.eulerAngles.x = -.pi / 2
                scene.rootNode.addChildNode(label)
            }
        }

        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.usesOrthographicProjection = true
        camera.camera?.orthographicScale = 1.64
        camera.position = SCNVector3(1.7, 5.4, 5.9)
        camera.look(at: SCNVector3(0, 0.22, 0.08))
        scene.rootNode.addChildNode(camera)
        view.pointOfView = camera

        if let studio = Bundle.main.url(forResource: "Studio", withExtension: "exr") {
            scene.lightingEnvironment.contents = studio
            scene.lightingEnvironment.intensity = 0.85
        }
        let lamp = SCNNode()
        lamp.light = SCNLight()
        lamp.light?.type = .directional
        lamp.light?.intensity = 950
        lamp.position = SCNVector3(-3, 5, 3)
        lamp.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(lamp)
    }

    func metti(_ disco: Disco, riduci: Bool) {
        if movimentoRidotto != riduci {
            movimentoRidotto = riduci
            SCNTransaction.begin()
            SCNTransaction.animationDuration = riduci ? 0 : 0.48
            SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeOut)
            braccio?.eulerAngles.z = -0.49
            SCNTransaction.commit()
        }
        guard discoKey != disco.id else { return }
        discoKey = disco.id
        copertina?.cancel()
        #if DEBUG
        if let file = Bundle.main.url(forResource: String(disco.id), withExtension: "jpg", subdirectory: "Covers"),
           let image = UIImage(contentsOfFile: file.path) {
            aggiornaEtichetta(disco, immagine: image)
            return
        }
        #endif
        aggiornaEtichetta(disco, immagine: nil)
        guard let url = URL(string: disco.cover), url.scheme == "https" else { return }
        copertina = Task { [weak self] in
            guard let (data, response) = try? await URLSession.shared.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let image = UIImage(data: data), !Task.isCancelled else { return }
            self?.aggiornaEtichetta(disco, immagine: image)
        }
    }

    private func aggiornaEtichetta(_ disco: Disco, immagine: UIImage?) {
        let bounds = CGRect(x: 0, y: 0, width: 256, height: 256)
        superficie.diffuse.contents = UIGraphicsImageRenderer(size: bounds.size).image { context in
            let circle = UIBezierPath(ovalIn: bounds)
            circle.addClip()
            if let immagine {
                let scale = max(bounds.width / immagine.size.width, bounds.height / immagine.size.height)
                let size = CGSize(width: immagine.size.width * scale, height: immagine.size.height * scale)
                immagine.draw(in: CGRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2,
                                         width: size.width, height: size.height))
            } else {
                UIColor(red: 0.90, green: 0.77, blue: 0.58, alpha: 1).setFill()
                context.fill(bounds)
                for (text, y, font) in [(disco.artist, 48, UIFont.systemFont(ofSize: 17)),
                                         (disco.title, 152, UIFont.systemFont(ofSize: 22, weight: .semibold))] {
                    let style = NSMutableParagraphStyle()
                    style.alignment = .center
                    (text as NSString).draw(in: CGRect(x: 42, y: y, width: 172, height: 54), withAttributes: [
                        .font: font, .foregroundColor: UIColor.darkText, .paragraphStyle: style,
                    ])
                }
            }
        }
        view.setNeedsDisplay()
    }

    func stop() { copertina?.cancel() }
}
