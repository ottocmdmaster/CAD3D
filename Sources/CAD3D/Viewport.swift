import SwiftUI
import SceneKit
import simd
#if os(macOS)
import AppKit
typealias SF = CGFloat
#else
import UIKit
typealias SF = Float
#endif

#if os(macOS)
final class PickView: SCNView {
    var onPick: ((String?, Bool) -> Void)?; private var down: NSPoint = .zero
    private var dragging: String?; private var last: V3?; private var lastY: CGFloat = 0
    private func hitID(_ p: NSPoint) -> String? {
        let hits = hitTest(p, options: [.searchMode: SCNHitTestSearchMode.closest.rawValue])
        var n = hits.first?.node; while let x = n, x.name == nil { n = x.parent }; return n?.name }
    /// průsečík paprsku z kurzoru s vodorovnou rovinou z=zPlane (souřadnice modelu)
    private func ground(_ p: NSPoint, z: Double) -> V3? {
        let c = ViewportController.shared.content
        let a = c.convertPosition(unprojectPoint(SCNVector3(p.x, p.y, 0)), from: nil), b = c.convertPosition(unprojectPoint(SCNVector3(p.x, p.y, 1)), from: nil)
        let dz = Double(b.z - a.z); if abs(dz) < 1e-9 { return nil }; let t = (z - Double(a.z)) / dz
        return V3(Double(a.x) + t * Double(b.x - a.x), Double(a.y) + t * Double(b.y - a.y), z) }
    override func mouseDown(with e: NSEvent) { down = e.locationInWindow; let p = convert(e.locationInWindow, from: nil); lastY = p.y
        if let id = hitID(p), MainActor.assumeIsolated({ Document.shared.selection.contains(id) }), !e.modifierFlags.contains(.shift) {
            dragging = id; MainActor.assumeIsolated { let d = Document.shared; d.checkpoint()
                last = ground(p, z: d.shape(id)?.position.z ?? 0) }
        } else { super.mouseDown(with: e) } }
    override func mouseDragged(with e: NSEvent) {
        guard let id = dragging else { super.mouseDragged(with: e); return }
        let p = convert(e.locationInWindow, from: nil)
        MainActor.assumeIsolated { let d = Document.shared; let sn = max(0.1, d.snap)
            if e.modifierFlags.contains(.option) { let dz = Double(p.y - lastY) * 0.5; lastY = p.y; d.move(id, by: V3(0, 0, dz)); return }
            guard let l = last, let g = ground(p, z: l.z) else { return }
            var dv = g - l; dv.x = (dv.x / sn).rounded() * sn; dv.y = (dv.y / sn).rounded() * sn
            if dv.x != 0 || dv.y != 0 { d.move(id, by: V3(dv.x, dv.y, 0)); last = V3(l.x + dv.x, l.y + dv.y, l.z) } } }
    override func mouseUp(with e: NSEvent) {
        if dragging != nil { dragging = nil; last = nil; return }
        super.mouseUp(with: e)
        let p = e.locationInWindow; guard hypot(p.x-down.x, p.y-down.y) < 4 else { return }
        onPick?(hitID(convert(p, from: nil)), e.modifierFlags.contains(.shift)) }
}
#endif

@MainActor final class ViewportController: NSObject {
    static let shared = ViewportController()
    let scene = SCNScene(); let world = SCNNode(); let content = SCNNode(); let cameraNode = SCNNode()
    weak var view: SCNView?
    override init() { super.init()
        world.eulerAngles.x = -.pi/2; scene.rootNode.addChildNode(world); world.addChildNode(content)
        scene.background.contents = PlatformColor(white: 0.93, alpha: 1)
        cameraNode.camera = SCNCamera(); cameraNode.camera!.zNear = 1; cameraNode.camera!.zFar = 20000
        scene.rootNode.addChildNode(cameraNode); setCamera(preset: "iso")
        let amb = SCNNode(); amb.light = SCNLight(); amb.light!.type = .ambient; amb.light!.intensity = 600; scene.rootNode.addChildNode(amb)
        let sun = SCNNode(); sun.light = SCNLight(); sun.light!.type = .directional; sun.light!.intensity = 900; sun.eulerAngles = SCNVector3(-0.9, 0.6, 0); scene.rootNode.addChildNode(sun)
        // mřížka na z=0
        let g = SCNNode(); var v = [SCNVector3](); let N = 1000.0, st = 50.0
        var k = -N; while k <= N { v += [SCNVector3(k,-N,0), SCNVector3(k,N,0), SCNVector3(-N,k,0), SCNVector3(N,k,0)]; k += st }
        let src = SCNGeometrySource(vertices: v); let idx = (0..<v.count).map { Int32($0) }
        let el = SCNGeometryElement(indices: idx, primitiveType: .line)
        g.geometry = SCNGeometry(sources: [src], elements: [el]); g.geometry!.firstMaterial!.diffuse.contents = PlatformColor(white: 0.75, alpha: 1)
        g.geometry!.firstMaterial!.lightingModel = .constant; world.addChildNode(g) }

    func setCamera(preset: String) {
        var lo = V3(repeating: 1e18), hi = V3(repeating: -1e18)
        for sh in Document.shared.shapes { let m = Geometry.cached(sh); if m.vertices.isEmpty { continue }; let bb = Geometry.bbox(m); lo = simd_min(lo, bb.0); hi = simd_max(hi, bb.1) }
        if lo.x > hi.x { lo = V3(-20,-20,0); hi = V3(20,20,20) }
        let c = (lo + hi) / 2; let r = max(30, simd_length(hi - lo) / 2); let d = r * 2.8
        let dir: V3 = { switch preset { case "front": return V3(0, 0.25, 1); case "back": return V3(0, 0.25, -1); case "left": return V3(-1, 0.25, 0)
            case "right": return V3(1, 0.25, 0); case "top": return V3(0, 1, 0.001); default: return V3(0.7, 0.6, 0.7) } }()
        let n = simd_normalize(dir); let tx = c.x, ty = c.z, tz = -c.y
        let target = SCNVector3(SF(tx), SF(ty), SF(tz))
        cameraNode.position = SCNVector3(SF(tx + n.x * d), SF(ty + n.y * d), SF(tz + n.z * d)); cameraNode.look(at: target)
        view?.defaultCameraController.stopInertia(); view?.pointOfView = cameraNode }
    func focus(ids: Set<String>) { setCamera(preset: "iso") }

    func snapshotPNG(width: Int, height: Int) -> Data? {
        guard let v = view else { return nil }
        let img = v.snapshot()
#if os(macOS)
        guard let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
#else
        return img.pngData()
#endif
    }

    func rebuild(_ doc: Document) {
        content.childNodes.forEach { $0.removeFromParentNode() }
        for it in Geometry.evaluate(doc.shapes, showHoles: doc.showHoles) {
            let m = it.mesh; if m.indices.isEmpty { continue }
            let vs = m.vertices.map { SCNVector3($0.x, $0.y, $0.z) }
            // plochý stínování: rozbalit vrcholy
            var fv = [SCNVector3](), fn = [SCNVector3](), idx = [Int32]()
            for i in stride(from: 0, to: m.indices.count - 2, by: 3) { let a = vs[m.indices[i]], b = vs[m.indices[i+1]], c = vs[m.indices[i+2]]
                let u = SCNVector3(b.x-a.x,b.y-a.y,b.z-a.z), w = SCNVector3(c.x-a.x,c.y-a.y,c.z-a.z)
                var n = SCNVector3(u.y*w.z-u.z*w.y, u.z*w.x-u.x*w.z, u.x*w.y-u.y*w.x); let l = max(1e-9, sqrt(n.x*n.x+n.y*n.y+n.z*n.z)); n = SCNVector3(n.x/l,n.y/l,n.z/l)
                for p in [a,b,c] { idx.append(Int32(fv.count)); fv.append(p); fn.append(n) } }
            let geo = SCNGeometry(sources: [SCNGeometrySource(vertices: fv), SCNGeometrySource(normals: fn)], elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
            let mat = SCNMaterial(); let sel = doc.selection.contains(it.shapeID)
            let col = PlatformColor(Color(hex: it.color)); mat.diffuse.contents = col; mat.isDoubleSided = true; mat.lightingModel = .blinn
            if it.isHole { mat.transparency = 0.45; mat.diffuse.contents = PlatformColor.gray }
            if sel { mat.emission.contents = PlatformColor(white: 0.25, alpha: 1) }
            geo.materials = [mat]; let n = SCNNode(geometry: geo); n.name = it.shapeID; content.addChildNode(n)
            if sel, m.indices.count < 2400 { let e = SCNNode(geometry: geo.copy() as? SCNGeometry); let m2 = SCNMaterial(); m2.fillMode = .lines; m2.diffuse.contents = PlatformColor.orange; m2.lightingModel = .constant; e.geometry?.materials = [m2]; n.addChildNode(e) } } }
}

#if os(macOS)
struct ViewportView: NSViewRepresentable {
    @ObservedObject var doc: Document
    func makeNSView(context: Context) -> PickView {
        let c = ViewportController.shared; let v = PickView(); v.scene = c.scene; v.pointOfView = c.cameraNode
        v.allowsCameraControl = true; v.antialiasingMode = .multisampling4X; v.autoenablesDefaultLighting = false
        v.onPick = { id, shift in Task { @MainActor in let d = Document.shared
            if let id { if shift { if d.selection.contains(id) { d.selection.remove(id) } else { d.selection.insert(id) } } else { d.selection = [id] } } else if !shift { d.selection = [] } } }
        c.view = v; return v }
    func updateNSView(_ v: PickView, context: Context) { ViewportController.shared.rebuild(doc) }
}
#endif
