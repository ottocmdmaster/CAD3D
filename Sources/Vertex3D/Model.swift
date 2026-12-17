import Foundation
import SwiftUI
import Combine

// ===== SDÍLENÝ KONTRAKT – neměnit bez domluvy =====
struct Vec3: Codable, Equatable { var x: Double; var y: Double; var z: Double
    init(_ x: Double = 0, _ y: Double = 0, _ z: Double = 0) { self.x = x; self.y = y; self.z = z } }

enum ShapeKind: String, Codable, CaseIterable { case box, sphere, cylinder, cone, torus, pyramid, wedge, text }

/// Jeden objekt scény. Osa Z = nahoru (jako Tinkercad/3D tisk). Jednotky mm. Úhly ve stupních.
struct Shape: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString.prefix(6).lowercased()
    var name: String
    var kind: ShapeKind
    var position = Vec3()          // střed základny (x,y), z = spodek
    var size = Vec3(20, 20, 20)    // šířka X, hloubka Y, výška Z
    var rotation = Vec3()          // Euler X,Y,Z ve stupních
    var color: String = "#3B82F6"  // hex
    var isHole = false             // díra = odečte se od ostatních
    var text: String? = nil        // jen pro kind == .text
    var sides: Int? = nil          // počet stran válce/kužele (default 48)
    var children: [Shape]? = nil   // členové skupiny (pro rozdělení)
    var mesh: MeshData? = nil      // pokud nenil, je to výsledek booleanu/importu (světové souřadnice, ignoruje kind/size)
}

/// Trojúhelníková síť ve SVĚTOVÝCH souřadnicích. Indexy po třech = trojúhelník, CCW zvenku.
extension Shape { /// barva skupiny přebarví všechny její členy
    mutating func setColor(_ c: String) { color = c; if children != nil { children = children!.map { var x = $0; if !x.isHole { x.setColor(c) }; return x } } } }

struct MeshData: Codable, Equatable { var vertices: [Vec3] = []; var indices: [Int] = [] }

/// Výsledek zpracování scény: objekty (nehole) sjednocené podle barvy/ID bez děr.
struct RenderItem { var shapeID: String; var color: String; var mesh: MeshData; var isHole: Bool }

@MainActor final class Document: ObservableObject {
    static let shared = Document()
    @Published var shapes: [Shape] = []
    @Published var selection: Set<String> = []
    @Published var showHoles = true          // díry zobrazit poloprůhledně
    @Published var gridSize: Double = 200
    @Published var snap: Double = 1          // mřížka pro posun, mm
    private var bag = Set<AnyCancellable>()
    init() {
        if let f = Project.read(URL(fileURLWithPath: NSHomeDirectory() + "/.vertex3d/autosave.vertex3D")) ?? Project.read(URL(fileURLWithPath: NSHomeDirectory() + "/.vertex3d/autosave.json")) {
            shapes = f.shapes; undoStack = f.undo; redoStack = f.redo; showHoles = f.showHoles; snap = f.snap }
        $shapes.dropFirst().sink { _ in Task { @MainActor in Project.autosave() } }.store(in: &bag) }
    static func translated(_ s: Shape, _ d: V3) -> Shape { var s = s
        if var m = s.mesh { for k in m.vertices.indices { m.vertices[k].x += d.x; m.vertices[k].y += d.y; m.vertices[k].z += d.z }; s.mesh = m }
        s.position.x += d.x; s.position.y += d.y; s.position.z += d.z
        s.children = s.children?.map { translated($0, d) }; return s }
    func move(_ id: String, by d: V3) { guard let i = shapes.firstIndex(where: { $0.id == id }) else { return }; shapes[i] = Document.translated(shapes[i], d) }
    /// Skupina = sjednocení vybraných těles, díry ve skupině se odečtou. Vrací id skupiny.
    @discardableResult func group(_ ids: Set<String>, name: String? = nil) -> String? {
        let ss = shapes.filter { ids.contains($0.id) }; guard ss.count >= 2 else { return nil }
        var g = Shape(name: name ?? "skupina", kind: .box); g.mesh = Geometry.groupMesh(ss); g.children = ss
        g.color = ss.first { !$0.isHole }?.color ?? ss[0].color
        checkpoint(); shapes.removeAll { ids.contains($0.id) }; shapes.append(g); selection = [g.id]; return g.id }
    func ungroup(_ id: String) { guard let g = shape(id), let ch = g.children else { return }
        checkpoint(); shapes.removeAll { $0.id == id }; shapes += ch; selection = Set(ch.map(\.id)) }
    var undoStack: [[Shape]] = []; var redoStack: [[Shape]] = []

    func checkpoint() { undoStack.append(shapes); redoStack.removeAll(); if undoStack.count > 100 { undoStack.removeFirst() } }
    func undo() { guard let p = undoStack.popLast() else { return }; redoStack.append(shapes); shapes = p; selection = selection.filter { id in shapes.contains { $0.id == id } } }
    func redo() { guard let n = redoStack.popLast() else { return }; undoStack.append(shapes); shapes = n }

    @discardableResult func add(_ s: Shape) -> Shape { checkpoint(); shapes.append(s); selection = [s.id]; return s }
    func update(_ id: String, _ f: (inout Shape) -> Void) { guard let i = shapes.firstIndex(where: { $0.id == id }) else { return }; checkpoint(); f(&shapes[i]) }
    func remove(_ ids: Set<String>) { checkpoint(); shapes.removeAll { ids.contains($0.id) }; selection.subtract(ids) }
    func shape(_ id: String) -> Shape? { shapes.first { $0.id == id } }
    func clear() { checkpoint(); shapes = []; selection = [] }
}

extension Color { init(hex: String) {
    var h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")); if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
    let v = UInt64(h, radix: 16) ?? 0x808080
    self.init(red: Double((v >> 16) & 255) / 255, green: Double((v >> 8) & 255) / 255, blue: Double(v & 255) / 255) } }

// ===== Háčky, které implementují jednotliví agenti (viz Stubs.swift – agent stub SMAŽE a nahradí svou verzí) =====
// A) Geometry.swift: enum Geometry { static func mesh(for: Shape) -> MeshData; static func evaluate(_ shapes:[Shape], showHoles:Bool) -> [RenderItem];
//                    static func boolean(_ op: BooleanOp, _ a: MeshData, _ b: MeshData) -> MeshData; static func stl(_ items:[RenderItem]) -> Data; static func obj(...) -> Data }
// B) Viewport.swift: @MainActor final class ViewportController { static let shared; func snapshotPNG(width:Int,height:Int) -> Data?; func setCamera(preset: String) ; func focus(ids:) }
// C) API.swift: final class APIServer { static let shared; func start(); var port: UInt16 }  + CommandExecutor.run(_ json:[String:Any]) async -> [String:Any]
// D) ChatPanel.swift: struct ChatPanel: View
enum BooleanOp: String { case union, subtract, intersect }
