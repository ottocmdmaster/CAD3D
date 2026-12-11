import SwiftUI
import SceneKit
import UIKit
import simd

/// Stav dotykového ovládání (výběr více tvarů)
@MainActor final class TouchState: ObservableObject { static let shared = TouchState(); @Published var multi = false }

/// Pohled 3D pro iPhone/iPad: jedním prstem otáčíš kameru, dvěma posouváš/zoomuješ; klepnutím vybereš tvar; vybraný tvar táhneš po podložce prstem.
final class MobilePickView: SCNView {
    var onPick: ((String?) -> Void)?
    private var dragging: String?; private var last: V3?; private var start: CGPoint = .zero; private var moved = false
    private func hitID(_ p: CGPoint) -> String? {
        let hits = hitTest(p, options: [.searchMode: SCNHitTestSearchMode.closest.rawValue])
        var n = hits.first?.node; while let x = n, x.name == nil { n = x.parent }; return n?.name }
    private func ground(_ p: CGPoint, z: Double) -> V3? {
        let c = ViewportController.shared.content
        let a = c.convertPosition(unprojectPoint(SCNVector3(p.x, p.y, 0)), from: nil), b = c.convertPosition(unprojectPoint(SCNVector3(p.x, p.y, 1)), from: nil)
        let dz = Double(b.z - a.z); if abs(dz) < 1e-9 { return nil }; let t = (z - Double(a.z)) / dz
        return V3(Double(a.x) + t * Double(b.x - a.x), Double(a.y) + t * Double(b.y - a.y), z) }
    private func endDrag() { dragging = nil; last = nil; allowsCameraControl = true }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if (event?.allTouches?.count ?? 1) == 1, let t = touches.first { let p = t.location(in: self); start = p; moved = false
            if let id = hitID(p), MainActor.assumeIsolated({ Document.shared.selection.contains(id) }) {
                dragging = id; allowsCameraControl = false
                MainActor.assumeIsolated { let d = Document.shared; d.checkpoint(); last = ground(p, z: d.shape(id)?.position.z ?? 0) } }
        } else if dragging != nil { endDrag() }
        super.touchesBegan(touches, with: event) }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let t = touches.first { let p = t.location(in: self); if hypot(p.x - start.x, p.y - start.y) > 8 { moved = true }
            if let id = dragging, moved, (event?.allTouches?.count ?? 1) == 1 {
                MainActor.assumeIsolated { let d = Document.shared; let sn = max(0.1, d.snap)
                    guard let l = last, let g = ground(p, z: l.z) else { return }
                    var dv = g - l; dv.x = (dv.x / sn).rounded() * sn; dv.y = (dv.y / sn).rounded() * sn
                    if dv.x != 0 || dv.y != 0 { d.move(id, by: V3(dv.x, dv.y, 0)); last = V3(l.x + dv.x, l.y + dv.y, l.z) } } } }
        super.touchesMoved(touches, with: event) }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesEnded(touches, with: event)
        if let t = touches.first, !moved, (event?.allTouches?.count ?? 1) <= 1 { onPick?(hitID(t.location(in: self))) }
        endDrag() }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { super.touchesCancelled(touches, with: event); endDrag() }
}

struct ViewportView: UIViewRepresentable {
    @ObservedObject var doc: Document
    func makeUIView(context: Context) -> MobilePickView {
        let c = ViewportController.shared; let v = MobilePickView(); v.scene = c.scene; v.pointOfView = c.cameraNode
        v.allowsCameraControl = true; v.antialiasingMode = .multisampling4X; v.autoenablesDefaultLighting = false
        v.onPick = { id in Task { @MainActor in let d = Document.shared
            guard let id else { if !TouchState.shared.multi { d.selection = [] }; return }
            if TouchState.shared.multi { if d.selection.contains(id) { d.selection.remove(id) } else { d.selection.insert(id) } } else { d.selection = [id] } } }
        c.view = v; return v }
    func updateUIView(_ v: MobilePickView, context: Context) { ViewportController.shared.rebuild(doc) }
}
