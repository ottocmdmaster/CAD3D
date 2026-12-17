import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// Celý projekt v jednom souboru .vertex3D (JSON): scéna vč. děr a skupin, historie kroků, konverzace s Claude, nastavení.
struct ProjectFile: Codable {
    var format = "vertex3d"
    var version = 1
    var saved = ISO8601DateFormatter().string(from: Date())
    var shapes: [Shape]
    var selection: [String] = []
    var undo: [[Shape]] = []          // jednotlivé kroky zpět (nejstarší první)
    var redo: [[Shape]] = []
    var showHoles = true
    var snap: Double = 1
    var chat: [ChatModel.Msg] = []    // historie asistence Claude
    var claudeSession: String? = nil  // id relace claude CLI (pro navázání)
}

@MainActor enum Project {
    static let ext = "vertex3D"
    /// Jednorázové přenesení dat ze starého názvu CAD3D (složky ~/.cad3d, ~/Documents/cad3D a autosave).
    static func migrateLegacy() {
        let fm = FileManager.default, h = NSHomeDirectory()
        func mv(_ a: String, _ b: String) { if fm.fileExists(atPath: a), !fm.fileExists(atPath: b) { try? fm.moveItem(atPath: a, toPath: b) } }
        mv(h + "/.cad3d", h + "/.vertex3d")
        try? fm.removeItem(atPath: h + "/.vertex3d/cad3d.sock")
        mv(h + "/.vertex3d/autosave.cad3D", h + "/.vertex3d/autosave.vertex3D")
        mv(h + "/Documents/cad3D", h + "/Documents/Vertex3D")
    }
    static let autosaveURL = URL(fileURLWithPath: NSHomeDirectory() + "/.vertex3d/autosave.vertex3D")
    private static var pending: Task<Void, Never>?

    /// načtení; podporuje i starý formát (jen pole tvarů)
    nonisolated static func read(_ url: URL) -> ProjectFile? {
        guard let d = try? Data(contentsOf: url) else { return nil }
        if let f = try? JSONDecoder().decode(ProjectFile.self, from: d) { return f }
        if let s = try? JSONDecoder().decode([Shape].self, from: d) { return ProjectFile(shapes: s) }
        return nil }

    static func snapshot() -> ProjectFile { let d = Document.shared, c = ChatModel.shared
        return ProjectFile(shapes: d.shapes, selection: Array(d.selection), undo: d.undoStack, redo: d.redoStack, showHoles: d.showHoles, snap: d.snap,
                           chat: c.msgs, claudeSession: c.session) }

    static func save(to url: URL) throws {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try e.encode(snapshot()).write(to: url, options: .atomic) }

    static func apply(_ f: ProjectFile) { let d = Document.shared, c = ChatModel.shared
        d.shapes = f.shapes; d.selection = Set(f.selection); d.undoStack = f.undo; d.redoStack = f.redo; d.showHoles = f.showHoles; d.snap = f.snap
        c.msgs = f.chat.isEmpty ? [ChatModel.Msg(role: "info", text: T("Projekt načten.", "Project loaded."))] : f.chat; c.session = f.claudeSession }

    static func load(from url: URL) -> Bool { guard let f = read(url) else { return false }; apply(f); return true }

    /// odložené automatické uložení (scéna i chat)
    static func autosave() { pending?.cancel()
        pending = Task { try? await Task.sleep(nanoseconds: 1_000_000_000); if !Task.isCancelled { try? save(to: autosaveURL) } } }

    static func saveDialog() { let p = NSSavePanel(); p.nameFieldStringValue = "projekt.vertex3D"; p.allowedContentTypes = [UTType(filenameExtension: ext) ?? .json]
        if p.runModal() == .OK, let u = p.url { do { try save(to: u) } catch { NSAlert(error: error).runModal() } } }
    static func openDialog() { let p = NSOpenPanel(); p.allowedContentTypes = [UTType(filenameExtension: ext) ?? .json, UTType(filenameExtension: "cad3D") ?? .json, .json]
        if p.runModal() == .OK, let u = p.url, !load(from: u) { let a = NSAlert(); a.messageText = T("Soubor nelze načíst", "Cannot open file"); a.runModal() } }
}
