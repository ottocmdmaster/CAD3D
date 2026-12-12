import SwiftUI
import SceneKit

/// Seznam STL ze složky ~/Documents/cad3D s náhledy; klik = vložení do scény.
@MainActor final class STLLibrary: ObservableObject {
    struct Item: Identifiable { let id: String; let url: URL; var thumb: NSImage? }
    @Published var items: [Item] = []
    static let dir = NSHomeDirectory() + "/Documents/cad3D"
    private var cache: [String: NSImage] = [:]
    private lazy var renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)

    func syncCloud() { guard CloudSync.enabled else { reload(); return }; let dir = URL(fileURLWithPath: Self.dir)
        Task.detached { let n = CloudSync.sync(local: dir); await MainActor.run { self.cloudNote = n == nil ? T("iCloud není dostupný (nainstaluj a spusť mobilní appku s iCloudem)", "iCloud unavailable (install and run the mobile app with iCloud)") : (n! > 0 ? T("iCloud: přeneseno souborů: ", "iCloud: files transferred: ") + "\(n!)" : T("iCloud: vše aktuální", "iCloud: up to date")); self.reload() } } }
    @Published var cloudNote = ""

    func reload() {
        try? FileManager.default.createDirectory(atPath: Self.dir, withIntermediateDirectories: true)
        let fs = ((try? FileManager.default.contentsOfDirectory(atPath: Self.dir)) ?? []).filter { $0.lowercased().hasSuffix(".stl") }.sorted()
        items = fs.map { f in let u = URL(fileURLWithPath: Self.dir + "/" + f); return Item(id: f, url: u, thumb: thumb(u)) } }

    func insert(_ it: Item) {
        guard let d = try? Data(contentsOf: it.url), let m = Geometry.importSTL(d) else { return }
        var s = Shape(name: (it.id as NSString).deletingPathExtension, kind: .box); s.mesh = m; Document.shared.add(s); ViewportController.shared.setCamera(preset: "iso") }

    private func thumb(_ u: URL) -> NSImage? {
        let mt = ((try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970 ?? 0)
        let key = "\(u.path)|\(mt)"; if let c = cache[key] { return c }
        guard let d = try? Data(contentsOf: u), let m = Geometry.importSTL(d), !m.indices.isEmpty else { return nil }
        let (lo, hi) = Geometry.bbox(m); let c = (lo + hi) / 2; let r = max(1, simd_length(hi - lo) / 2)
        var fv = [SCNVector3](), fn = [SCNVector3](), idx = [Int32]()
        for i in stride(from: 0, to: m.indices.count - 2, by: 3) {
            let p = (0..<3).map { m.vertices[m.indices[i + $0]] }; let a = V3(p[0].x, p[0].y, p[0].z), b = V3(p[1].x, p[1].y, p[1].z), cc = V3(p[2].x, p[2].y, p[2].z)
            let n = simd_normalize(simd_cross(b - a, cc - a))
            for v in [a, b, cc] { idx.append(Int32(fv.count)); fv.append(SCNVector3(v.x - c.x, v.z - c.z, -(v.y - c.y))); fn.append(SCNVector3(n.x, n.z, -n.y)) } }
        let g = SCNGeometry(sources: [SCNGeometrySource(vertices: fv), SCNGeometrySource(normals: fn)], elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
        let mat = SCNMaterial(); mat.diffuse.contents = NSColor(calibratedRed: 0.35, green: 0.55, blue: 0.9, alpha: 1); mat.isDoubleSided = true; g.materials = [mat]
        let sc = SCNScene(); sc.background.contents = NSColor(white: 0.93, alpha: 1); sc.rootNode.addChildNode(SCNNode(geometry: g))
        let cam = SCNNode(); cam.camera = SCNCamera(); cam.camera!.zNear = 0.1; cam.camera!.zFar = r * 20
        let n = simd_normalize(V3(0.7, 0.6, 0.7)) * (r * 2.8); cam.position = SCNVector3(n.x, n.y, n.z); cam.look(at: SCNVector3(0, 0, 0)); sc.rootNode.addChildNode(cam)
        let l = SCNNode(); l.light = SCNLight(); l.light!.type = .omni; l.position = SCNVector3(n.x * 1.5, n.y * 2, n.z * 0.5); sc.rootNode.addChildNode(l)
        let amb = SCNNode(); amb.light = SCNLight(); amb.light!.type = .ambient; amb.light!.intensity = 500; sc.rootNode.addChildNode(amb)
        renderer.scene = sc; renderer.pointOfView = cam
        let img = renderer.snapshot(atTime: 0, with: CGSize(width: 192, height: 192), antialiasingMode: .multisampling4X); cache[key] = img; return img }
}

struct STLLibraryButton: View {
    @AppStorage("lang") var lang = Lang.defaultCode
    @StateObject var lib = STLLibrary(); @State var open = false
    var body: some View {
        Button { lib.reload(); lib.syncCloud(); open.toggle() } label: { Label("STL", systemImage: "folder") }.buttonStyle(.bordered)
            .popover(isPresented: $open, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack { Text(T("Knihovna STL", "STL library")).font(.headline); Spacer(); Button { NSWorkspace.shared.open(URL(fileURLWithPath: STLLibrary.dir)) } label: { Image(systemName: "arrow.up.forward.app") }.help(T("Otevřít složku ~/Documents/cad3D", "Open folder ~/Documents/cad3D")) }
                    if !lib.cloudNote.isEmpty { Label(lib.cloudNote, systemImage: "icloud").font(.caption).foregroundStyle(.secondary) }
                    if lib.items.isEmpty { Text(T("Složka ~/Documents/cad3D neobsahuje žádné .stl", "Folder ~/Documents/cad3D contains no .stl files")).foregroundStyle(.secondary).font(.caption) }
                    ScrollView { LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
                        ForEach(lib.items) { it in
                            Button { lib.insert(it); open = false } label: { VStack(spacing: 2) {
                                Group { if let t = it.thumb { Image(nsImage: t).resizable().scaledToFit() } else { Image(systemName: "cube").font(.largeTitle).foregroundStyle(.secondary) } }.frame(width: 96, height: 96).cornerRadius(6)
                                Text((it.id as NSString).deletingPathExtension).font(.caption).lineLimit(1).frame(width: 96) } }.buttonStyle(.plain) } } }
                }.padding(10).frame(width: 360, height: 340) } }
}
