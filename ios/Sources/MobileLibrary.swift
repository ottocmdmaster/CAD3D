import SwiftUI
import SceneKit
import simd

/// Lokální úložiště appky: složka Documents/cad3D v iPhonu (vidět v appce Soubory → Vertex 3D). Modely STL s náhledy a projekty .cad3D.
@MainActor final class LocalStore: ObservableObject {
    static let shared = LocalStore()
    struct Item: Identifiable { let id: String; let url: URL; var thumb: UIImage? }
    @Published var stls: [Item] = []; @Published var projects: [Item] = []
    static var dir: URL { let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("cad3D"); try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); return d }
    private var cache: [String: UIImage] = [:]
    private lazy var renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)

    @Published var cloudStatus = ""
    /// synchronizace s iCloud Drive na pozadí, pak načtení seznamu
    func sync() { guard CloudSync.enabled else { cloudStatus = ""; reload(); return }; let dir = Self.dir
        Task.detached { let n = CloudSync.sync(local: dir); await MainActor.run { self.cloudStatus = n == nil ? T("iCloud není dostupný (přihlas se v Nastavení iPhonu)", "iCloud unavailable (sign in in iOS Settings)") : T("iCloud: synchronizováno", "iCloud: synced"); self.reload() } } }

    func reload() {
        let fs = ((try? FileManager.default.contentsOfDirectory(at: Self.dir, includingPropertiesForKeys: nil)) ?? []).sorted { $0.lastPathComponent < $1.lastPathComponent }
        stls = fs.filter { $0.pathExtension.lowercased() == "stl" }.map { Item(id: $0.lastPathComponent, url: $0, thumb: thumb($0)) }
        projects = fs.filter { $0.pathExtension.lowercased() == "cad3d" }.map { Item(id: $0.lastPathComponent, url: $0, thumb: nil) } }

    func uniqueURL(_ name: String, ext: String) -> URL { var u = Self.dir.appendingPathComponent(name + "." + ext); var i = 2
        while FileManager.default.fileExists(atPath: u.path) { u = Self.dir.appendingPathComponent("\(name) \(i)." + ext); i += 1 }; return u }
    func saveProject(named n: String) { try? Project.save(to: uniqueURL(n.isEmpty ? "projekt" : n, ext: "cad3D")); sync() }
    func saveSTL(named n: String) { try? Geometry.stl(Geometry.evaluate(Document.shared.shapes, showHoles: false)).write(to: uniqueURL(n.isEmpty ? "model" : n, ext: "stl")); sync() }
    func addExternal(_ u: URL) { let ok = u.startAccessingSecurityScopedResource(); defer { if ok { u.stopAccessingSecurityScopedResource() } }
        try? FileManager.default.copyItem(at: u, to: uniqueURL(u.deletingPathExtension().lastPathComponent, ext: u.pathExtension)); sync() }
    func delete(_ it: Item) { try? FileManager.default.removeItem(at: it.url); reload() }
    func insert(_ it: Item) { guard let d = try? Data(contentsOf: it.url), let m = Geometry.importSTL(d) else { return }
        var s = Shape(name: it.url.deletingPathExtension().lastPathComponent, kind: .box); s.mesh = m; Document.shared.add(s); ViewportController.shared.setCamera(preset: "iso") }
    func open(_ it: Item) -> Bool { Project.load(from: it.url) }

    private func thumb(_ u: URL) -> UIImage? {
        let mt = ((try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970 ?? 0)
        let key = "\(u.path)|\(mt)"; if let c = cache[key] { return c }
        guard let d = try? Data(contentsOf: u), let m = Geometry.importSTL(d), !m.indices.isEmpty else { return nil }
        let (lo, hi) = Geometry.bbox(m); let c = (lo + hi) / 2; let r = max(1, simd_length(hi - lo) / 2)
        var fv = [SCNVector3](), fn = [SCNVector3](), idx = [Int32]()
        for i in stride(from: 0, to: m.indices.count - 2, by: 3) {
            let p = (0..<3).map { m.vertices[m.indices[i + $0]] }; let a = V3(p[0].x, p[0].y, p[0].z), b = V3(p[1].x, p[1].y, p[1].z), cc = V3(p[2].x, p[2].y, p[2].z)
            let n = simd_normalize(simd_cross(b - a, cc - a))
            for v in [a, b, cc] { idx.append(Int32(fv.count)); fv.append(SCNVector3(SF(v.x - c.x), SF(v.z - c.z), SF(-(v.y - c.y)))); fn.append(SCNVector3(SF(n.x), SF(n.z), SF(-n.y))) } }
        let g = SCNGeometry(sources: [SCNGeometrySource(vertices: fv), SCNGeometrySource(normals: fn)], elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
        let mat = SCNMaterial(); mat.diffuse.contents = UIColor(red: 0.35, green: 0.55, blue: 0.9, alpha: 1); mat.isDoubleSided = true; g.materials = [mat]
        let sc = SCNScene(); sc.background.contents = UIColor(white: 0.93, alpha: 1); sc.rootNode.addChildNode(SCNNode(geometry: g))
        let cam = SCNNode(); cam.camera = SCNCamera(); cam.camera!.zNear = 0.1; cam.camera!.zFar = r * 20
        let n = simd_normalize(V3(0.7, 0.6, 0.7)) * (r * 2.8); cam.position = SCNVector3(SF(n.x), SF(n.y), SF(n.z)); cam.look(at: SCNVector3(0, 0, 0)); sc.rootNode.addChildNode(cam)
        let l = SCNNode(); l.light = SCNLight(); l.light!.type = .omni; l.position = SCNVector3(SF(n.x * 1.5), SF(n.y * 2), SF(n.z * 0.5)); sc.rootNode.addChildNode(l)
        let amb = SCNNode(); amb.light = SCNLight(); amb.light!.type = .ambient; amb.light!.intensity = 500; sc.rootNode.addChildNode(amb)
        renderer.scene = sc; renderer.pointOfView = cam
        let img = renderer.snapshot(atTime: 0, with: CGSize(width: 192, height: 192), antialiasingMode: .multisampling4X); cache[key] = img; return img }
}

struct LibrarySheet: View {
    @ObservedObject var store = LocalStore.shared; var close: () -> Void; var addFile: () -> Void
    @State private var name = ""; @State private var asking: String?
    var body: some View { List {
        Section(T("Uložit do zařízení", "Save to device")) {
            Button { asking = "project" } label: { Label(T("Uložit projekt .cad3D", "Save project .cad3D"), systemImage: "externaldrive") }
            Button { asking = "stl" } label: { Label(T("Uložit model jako STL", "Save model as STL"), systemImage: "cube") }
            Button(action: addFile) { Label(T("Přidat soubor ze Souborů…", "Add a file from Files…"), systemImage: "plus") } }
        if CloudSync.enabled, !store.cloudStatus.isEmpty { Section { Label(store.cloudStatus, systemImage: "icloud").font(.caption) } }
        Section(T("Modely STL", "STL models")) {
            if store.stls.isEmpty { Text(T("Zatím žádné. Přidej STL, nebo ho zkopíruj v appce Soubory do Vertex 3D.", "None yet. Add an STL, or copy one into Vertex 3D in the Files app.")).font(.caption).foregroundStyle(.secondary) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], spacing: 8) { ForEach(store.stls) { it in
                Button { store.insert(it); close() } label: { VStack(spacing: 2) {
                    Group { if let t = it.thumb { Image(uiImage: t).resizable().scaledToFit() } else { Image(systemName: "cube").font(.largeTitle).foregroundStyle(.secondary) } }.frame(width: 90, height: 90).cornerRadius(6)
                    Text(it.url.deletingPathExtension().lastPathComponent).font(.caption).lineLimit(1) } }.buttonStyle(.plain)
                    .contextMenu { Button(role: .destructive) { store.delete(it) } label: { Label(T("Smazat", "Delete"), systemImage: "trash") } } } } }
        Section(T("Projekty", "Projects")) {
            ForEach(store.projects) { it in Button { if store.open(it) { close() } } label: { Label(it.url.deletingPathExtension().lastPathComponent, systemImage: "doc") } }
                .onDelete { for i in $0 { store.delete(store.projects[i]) } } }
    }
    .onAppear { store.reload(); store.sync() }
    .alert(T("Název", "Name"), isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } })) {
        TextField(T("Název", "Name"), text: $name); Button("OK") { if asking == "stl" { store.saveSTL(named: name) } else { store.saveProject(named: name) }; name = "" }; Button(T("Zrušit", "Cancel"), role: .cancel) { name = "" } } }
}
