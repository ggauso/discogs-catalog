import SceneKit
import SwiftUI

enum VistaCollezione: String, CaseIterable {
    case banco, console, sintonico, scaffale

    static func preferenceKey(account: Int) -> String {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-test-collection-view") {
            return "test.collectionView.\(account)"
        }
        #endif
        return "collectionView.\(account)"
    }

    var name: LocalizedStringKey {
        switch self {
        case .banco: "Banco A1"
        case .console: "Console"
        case .sintonico: "Sintonico"
        case .scaffale: "Scaffale"
        }
    }

    var description: LocalizedStringKey {
        switch self {
        case .banco: "Jukebox in ciliegia e cromo"
        case .console: "Mobile in noce e tela"
        case .sintonico: "Jukebox da tavolo in smalto"
        case .scaffale: "Copertine da sfogliare"
        }
    }

    var asset: String {
        switch self {
        case .banco, .scaffale: "Banco"
        case .console: "Console"
        case .sintonico: "Sintonico"
        }
    }
}

struct BancoView: UIViewRepresentable {
    let disco, seguente: Disco
    let posizione: Int
    let caricato, riduci: Bool
    let sfoglia: (Int) -> Void
    let tasto: (Int) -> Void
    let dettagli: () -> Void
    let sulPiatto: () -> Void
    var rotazioneLibera = false
    var dettagliSeguente: (() -> Void)? = nil

    var modello: VistaCollezione = .banco

    func makeCoordinator() -> Banco { Banco(modello: modello) }

    func makeUIView(context: Context) -> SCNView {
        context.coordinator.view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        context.coordinator.update(self)
    }

    static func dismantleUIView(_ view: SCNView, coordinator: Banco) {
        coordinator.stop()
    }
}

@MainActor
final class Banco: NSObject {
    let view = SCNView()
    private let mobile = SCNNode()
    private var sleeves = [SCNNode]()
    private var keys = [SCNNode?]()
    private var mechanism: [(part: SCNNode, offset: SIMD3<Float>)] = []
    private var input: BancoView?
    private var coverDrag = false
    private var initialYaw: Float = 0
    private var displayLink: CADisplayLink?
    private var start: CFTimeInterval = 0
    private var frameTime: TimeInterval = 0
    private var origin: TimeInterval = 0
    private var destination: TimeInterval = 0
    private var requests = [Int: Task<Void, Never>]()
    private let images = NSCache<NSNumber, UIImage>()
    // Ends just inside the final USD sample, before its single-shot clip releases.
    private let end: TimeInterval = 0.78
    private let red = UIColor(red: 0.57, green: 0.12, blue: 0.07, alpha: 1)
    private let ivory = UIColor(red: 0.89, green: 0.79, blue: 0.62, alpha: 1)

    init(modello: VistaCollezione) {
        super.init()
        let scene = SCNScene()
        view.scene = scene
        view.backgroundColor = .clear
        view.isOpaque = false
        view.antialiasingMode = .multisampling4X
        scene.rootNode.addChildNode(mobile)
        let asset = Bundle.main.url(forResource: modello.asset, withExtension: "usdz")
        let fallback = Bundle.main.url(forResource: VistaCollezione.banco.asset, withExtension: "usdz")
        let modello = asset == nil ? .banco : modello
        if let url = asset ?? fallback,
           let model = try? SCNScene(url: url, options: [
                .animationImportPolicy: SCNSceneSource.AnimationImportPolicy.playUsingSceneTimeBase
           ]) {
            let assembly = model.rootNode.clone()
            mobile.addChildNode(assembly)
            // Keep the moving assemblies in their original Blender coordinate system.
            // Each drawer recesses behind the sleeves until they open.
            var moving: [SCNNode] = []
            assembly.enumerateChildNodes { node, _ in
                let name = node.name ?? ""
                if ["Magazzino_", "Piatto_verticale", "Disco_in_trasferimento", "Fulcro_della_pinza",
                    "Leva_di_trasferimento", "Guida_inferiore"].contains(where: name.hasPrefix) {
                    moving.append(node)
                }
            }
            for node in moving {
                guard let parent = node.parent else { continue }
                let drawer = SCNNode()
                parent.addChildNode(drawer)
                drawer.addChildNode(node)
                // Blender's parent axes can differ from the camera's world axes.
                let local = parent.convertVector(SCNVector3(0, 0, -1.05), from: nil)
                drawer.simdPosition = SIMD3(Float(local.x), Float(local.y), Float(local.z))
                mechanism.append((drawer, drawer.simdPosition))
            }
        }
        keys = (1...4).map { mobile.childNode(withName: "Tasto_\($0)", recursively: true) }
        for side in 0...1 {
            let holder = SCNNode()
            holder.name = "busta\(side)"
            holder.position = SCNVector3(side == 0 ? -0.99 : 1.0, modello == .sintonico ? 1.94 : 2.40, 0.92)
            let backing = SCNBox(width: 1.87, height: 1.87, length: 0.052, chamferRadius: 0.024)
            backing.firstMaterial?.diffuse.contents = ivory
            holder.geometry = backing
            let plane = SCNPlane(width: 1.78, height: 1.78)
            let surface = SCNMaterial()
            surface.lightingModel = .constant
            surface.isDoubleSided = true
            plane.materials = [surface]
            let face = SCNNode(geometry: plane)
            face.position.z = 0.029
            face.name = holder.name
            holder.addChildNode(face)
            sleeves.append(holder)
            mobile.addChildNode(holder)
        }
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.usesOrthographicProjection = true
        camera.camera?.orthographicScale = 2.23
        let cameraHeight: Float = modello == .sintonico ? 1.70 : 1.94
        camera.position = SCNVector3(4.8, cameraHeight + 2.56, 14)
        camera.look(at: SCNVector3(0, cameraHeight, 0.26))
        scene.rootNode.addChildNode(camera)
        view.pointOfView = camera
        if let studio = Bundle.main.url(forResource: "Studio", withExtension: "exr") {
            scene.lightingEnvironment.contents = studio
            scene.lightingEnvironment.intensity = 0.85
        }
        for (x,y,z,intensity) in [(-4,7,6,850),(4,5,2,520)] {
            let lamp = SCNNode()
            lamp.light = SCNLight()
            lamp.light?.type = .directional
            lamp.light?.intensity = CGFloat(intensity)
            lamp.position = SCNVector3(x,y,z)
            lamp.look(at: SCNVector3(0,2,0))
            scene.rootNode.addChildNode(lamp)
        }
        view.sceneTime = 0
        view.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tap(_:))))
        let pan = UIPanGestureRecognizer(target: self, action: #selector(drag(_:)))
        pan.delegate = self
        view.addGestureRecognizer(pan)
    }

    func update(_ next: BancoView) {
        let old = input
        input = next
        if old?.disco.id != next.disco.id || old?.seguente.id != next.seguente.id {
            for (index, item) in [next.disco,next.seguente].enumerated() { cover(item, slot: index) }
        }
        if old?.posizione != next.posizione {
            for (i, key) in keys.enumerated() {
                let active = i == next.posizione
                tint(key, color: active ? red : ivory)
                let letter = mobile.childNode(withName: "A\(i + 1)", recursively: true)
                tint(letter, color: active ? .white : .black)
            }
        }
        view.setNeedsDisplay()
        if old?.caricato != next.caricato || old?.riduci != next.riduci {
            showMechanism(next.caricato, immediately: next.riduci || old == nil)
        }
    }

    private func tint(_ part: SCNNode?, color: UIColor) {
        guard let part else { return }
        tintGeometry(part, color: color)
        part.enumerateChildNodes { node, _ in tintGeometry(node, color: color) }
    }

    private func tintGeometry(_ node: SCNNode, color: UIColor) {
        guard let geom = node.geometry?.copy() as? SCNGeometry,
              let mat = geom.firstMaterial?.copy() as? SCNMaterial else { return }
        mat.diffuse.contents = color
        geom.materials = [mat]
        node.geometry = geom
    }

    private func cover(_ item: Disco, slot: Int) {
        let mat = sleeves[slot].childNodes[0].geometry!.firstMaterial!
        if let image = images.object(forKey: NSNumber(value: item.id)) {
            mat.diffuse.contents = image; return
        }
        if let url = Bundle.main.url(forResource: String(item.id), withExtension: "jpg", subdirectory: "Covers"),
           let image = UIImage(contentsOfFile: url.path) {
            images.setObject(image, forKey: NSNumber(value: item.id))
            mat.diffuse.contents = image
            return
        }
        mat.diffuse.contents = paper(item)
        guard requests[item.id] == nil, let url = URL(string: item.cover), url.scheme == "https" else { return }
        requests[item.id] = Task { [weak self] in
            defer { self?.requests[item.id] = nil }
            guard let (data, response) = try? await URLSession.shared.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let image = UIImage(data: data), !Task.isCancelled, let self else { return }
            images.setObject(image, forKey: NSNumber(value: item.id))
            for (i, id) in [input?.disco.id,input?.seguente.id].enumerated() where id == item.id {
                sleeves[i].childNodes[0].geometry?.firstMaterial?.diffuse.contents = image
            }
            view.setNeedsDisplay()
        }
    }

    private func paper(_ item: Disco) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 320, height: 320)).image { ctx in
            ivory.setFill(); ctx.fill(CGRect(x: 0,y: 0,width: 320,height: 320))
            for (text, y, size) in [(item.artist, 24, 21), (item.title, 100, 36)] {
                (text as NSString).draw(in: CGRect(x: 18,y: y,width: 284,height: 200), withAttributes: [
                    .font: UIFont(name: "Georgia", size: CGFloat(size))!,
                    .foregroundColor: UIColor.darkText
                ])
            }
        }
    }

    private func showMechanism(_ loaded: Bool, immediately: Bool) {
        displayLink?.invalidate()
        origin = frameTime
        destination = loaded ? end : 0
        if immediately || origin == destination {
            pose(at: destination)
            if loaded { DispatchQueue.main.async { [weak self] in self?.didLoad() } }
            return
        }
        start = CACurrentMediaTime()
        let clock = CADisplayLink(target: self, selector: #selector(tick))
        displayLink = clock
        clock.add(to: .main, forMode: .common)
    }

    @objc private func tick() {
        let fraction = min(1, (CACurrentMediaTime() - start) / max(0.12, 1.3 * abs(destination - origin) / end))
        pose(at: fraction == 1 ? destination : origin + (destination - origin) * fraction)
        if fraction >= 1 {
            displayLink?.invalidate(); displayLink = nil
            didLoad()
        }
    }

    private func didLoad() {
        if input?.caricato == true && frameTime == end { input?.sulPiatto() }
    }

    private func pose(at time: TimeInterval) {
        frameTime = time
        let opening = Float(min(1, time / 0.20))
        for (part, offset) in mechanism { part.simdPosition = offset * (1 - opening) }
        for (index, sleeve) in sleeves.enumerated() {
            sleeve.opacity = CGFloat(1 - opening)
            sleeve.isHidden = opening >= 1
            sleeve.eulerAngles.y = (index == 0 ? -1 : 1) * opening * 0.95
        }
        view.sceneTime = max(0, (time - 0.20) / (end - 0.20) * end)
        view.setNeedsDisplay()
    }

    private func hit(at point: CGPoint) -> String {
        var node = view.hitTest(point, options: nil).first?.node
        while let part = node {
            let name = part.name ?? ""
            if name.hasPrefix("busta") || name.hasPrefix("Tasto_") || ["A1","A2","A3","A4"].contains(name) { return name }
            node = part.parent
        }
        return ""
    }

    @objc private func tap(_ gesture: UITapGestureRecognizer) {
        let point = gesture.location(in: view)
        // A physical key is slimmer than a thumb. Resolve the nearest key within
        // its projected 44-point target before falling back to mesh hit testing.
        let targets = keys.enumerated().compactMap { i, key -> (Int, CGFloat)? in
            guard let key else { return nil }
            let center = view.projectPoint(key.presentation.worldPosition)
            let dx = abs(point.x - CGFloat(center.x)), dy = abs(point.y - CGFloat(center.y))
            return dx <= 22 && dy <= 22 ? (i, dx * dx + dy * dy) : nil
        }
        if let nearest = targets.min(by: { $0.1 < $1.1 }) {
            input?.tasto(nearest.0)
            return
        }
        let name = hit(at: point)
        if name == "busta0" { input?.dettagli() }
        else if name == "busta1" {
            if let apri = input?.dettagliSeguente { apri() } else { input?.sfoglia(1) }
        }
        else if let n = Int(String(name.suffix(1))), (1...4).contains(n) { input?.tasto(n - 1) }
    }

    @objc private func drag(_ pan: UIPanGestureRecognizer) {
        let dx = pan.translation(in: view).x
        switch pan.state {
        case .began:
            let point = pan.location(in: view)
            coverDrag = hit(at: CGPoint(x: point.x - dx,y: point.y)).hasPrefix("busta")
            initialYaw = mobile.eulerAngles.y
        case .changed:
            if input?.riduci == false || input?.rotazioneLibera == true {
                if coverDrag { sleeves[0].eulerAngles.y = Float(max(-0.55, min(0.55, dx / 170))) }
                else if input?.rotazioneLibera == true { mobile.eulerAngles.y = initialYaw + Float(dx / 100) }
                else { mobile.eulerAngles.y = initialYaw + Float(max(-0.48,min(0.48,dx / 240))) }
            }
        case .ended,.cancelled,.failed:
            SCNTransaction.begin()
            SCNTransaction.animationDuration = input?.riduci == true ? 0 : 0.19
            if coverDrag { sleeves[0].eulerAngles.y = 0 }
            if input?.rotazioneLibera != true || coverDrag { mobile.eulerAngles.y = coverDrag ? initialYaw : 0 }
            SCNTransaction.commit()
            if coverDrag && pan.state == .ended && abs(dx) >= 30 { input?.sfoglia(dx < 0 ? 1 : -1) }
        default: break
        }
    }

    func stop() {
        displayLink?.invalidate()
        for task in requests.values { task.cancel() }
    }
}

extension Banco: UIGestureRecognizerDelegate {
    func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
        let velocity = pan.velocity(in: view)
        return abs(velocity.x) > abs(velocity.y)
    }
}
