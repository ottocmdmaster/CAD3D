import Foundation
import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#endif

/// Celý projekt v jednom souboru .cad3D (JSON): scéna vč. děr a skupin, historie kroků, konverzace s Claude, nastavení.
struct ProjectFile: Codable {
    var format = "cad3d"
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
    static let ext = "cad3D"
    static let autosaveURL = URL(fileURLWithPath: NSHomeDirectory() + "/.cad3d/autosave.cad3D")
    private static var pending: Task<Void, Never>?

    /// načtení; podporuje i starý formát (jen pole tvarů)
    nonisolated static func read(_ url: URL) -> ProjectFile? {
        guard let d = try? Data(contentsOf: url) else { return nil }; return decode(d) }
    nonisolated static func decode(_ d: Data) -> ProjectFile? {
        if let f = try? JSONDecoder().decode(ProjectFile.self, from: d) { return f }
        if let s = try? JSONDecoder().decode([Shape].self, from: d) { return ProjectFile(shapes: s) }
        return nil }

    static func snapshot() -> ProjectFile { let d = Document.shared, c = ChatModel.shared
        return ProjectFile(shapes: d.shapes, selection: Array(d.selection), undo: d.undoStack, redo: d.redoStack, showHoles: d.showHoles, snap: d.snap,
                           chat: c.msgs, claudeSession: c.session) }

    static func data() throws -> Data { let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]; return try e.encode(snapshot()) }

    static func save(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data().write(to: url, options: .atomic) }

    static func apply(_ f: ProjectFile) { let d = Document.shared, c = ChatModel.shared
        d.shapes = f.shapes; d.selection = Set(f.selection); d.undoStack = f.undo; d.redoStack = f.redo; d.showHoles = f.showHoles; d.snap = f.snap
        c.msgs = f.chat.isEmpty ? [ChatModel.Msg(role: "info", text: T("Projekt načten.", "Project loaded."))] : f.chat; c.session = f.claudeSession }

    static func load(from url: URL) -> Bool { guard let f = read(url) else { return false }; apply(f); return true }

    /// odložené automatické uložení (scéna i chat)
    static func autosave() { pending?.cancel()
        pending = Task { try? await Task.sleep(nanoseconds: 1_000_000_000); if !Task.isCancelled { try? save(to: autosaveURL) } } }

#if os(macOS)
    static func saveDialog() { let p = NSSavePanel(); p.nameFieldStringValue = "projekt.cad3D"; p.allowedContentTypes = [UTType(filenameExtension: ext) ?? .json]
        if p.runModal() == .OK, let u = p.url { do { try save(to: u) } catch { NSAlert(error: error).runModal() } } }
    static func openDialog() { let p = NSOpenPanel(); p.allowedContentTypes = [UTType(filenameExtension: ext) ?? .json, .json]
        if p.runModal() == .OK, let u = p.url, !load(from: u) { let a = NSAlert(); a.messageText = T("Soubor nelze načíst", "Cannot open file"); a.runModal() } }
#endif
}
