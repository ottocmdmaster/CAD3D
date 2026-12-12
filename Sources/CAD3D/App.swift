import SwiftUI
import UniformTypeIdentifiers

@main struct CAD3DApp: App {
    @AppStorage("lang") var lang = Lang.defaultCode
    init() {
#if !APPSTORE
        APIServer.shared.start()
#endif
        NSApplication.shared.setActivationPolicy(.regular); NSApplication.shared.applicationIconImage = AppLogo.image; NSApplication.shared.activate(ignoringOtherApps: true) }
    var body: some Scene { WindowGroup("Vertex 3D") { ContentView() }.defaultSize(width: 1500, height: 900)
        .commands { CommandMenu(T("Jazyk", "Language")) { ForEach(Strings.names, id: \.code) { l in Button { lang = l.code } label: { if lang == l.code { Label(l.native, systemImage: "checkmark") } else { Text(l.native) } } } }
            CommandGroup(replacing: .saveItem) { Button(T("Otevřít projekt…", "Open project…")) { Project.openDialog() }.keyboardShortcut("o"); Button(T("Uložit projekt…", "Save project…")) { Project.saveDialog() }.keyboardShortcut("s") }
            CommandGroup(replacing: .undoRedo) { Button(T("Zpět", "Undo")) { Document.shared.undo() }.keyboardShortcut("z"); Button(T("Znovu", "Redo")) { Document.shared.redo() }.keyboardShortcut("z", modifiers: [.command, .shift]) } } }
}

struct ContentView: View {
    @AppStorage("lang") var lang = Lang.defaultCode
    @ObservedObject var doc = Document.shared
    var body: some View {
        HStack(spacing: 0) {
            Palette(doc: doc).frame(width: 200)
            Divider()
            ZStack(alignment: .topLeading) { ViewportView(doc: doc)
                HStack { STLLibraryButton(); ForEach(["iso","front","right","top"], id: \.self) { p in Button(p) { ViewportController.shared.setCamera(preset: p) }.buttonStyle(.bordered) } }.padding(8) }
            Divider()
            Inspector(doc: doc).frame(width: 230)
            Divider()
            ChatPanel()
        }
        .onAppear { Lang.firstRunPrompt() }
    }
}

struct Palette: View { @ObservedObject var doc: Document; @AppStorage("lang") var lang = Lang.defaultCode
    var body: some View { ScrollView { VStack(alignment: .leading, spacing: 6) {
        HStack(spacing: 6) { Image(nsImage: AppLogo.image).resizable().frame(width: 30, height: 30); Text("Vertex 3D").font(.headline) }.padding(.bottom, 4)
        Text(T("Tvary", "Shapes")).font(.headline)
        ForEach(ShapeKind.allCases.filter { $0 != .text }, id: \.self) { k in
            Button { doc.add(Shape(name: k.rawValue, kind: k, size: k == .sphere ? Vec3(20,20,20) : Vec3(20,20,20))) } label: { Label(k.rawValue.capitalized, systemImage: icon(k)).frame(maxWidth: .infinity, alignment: .leading) }.buttonStyle(.bordered) }
        Button { doc.add(Shape(name: "text", kind: .text, size: Vec3(20, 20, 4), text: "Text")) } label: { Label(T("Text", "Text"), systemImage: "textformat").frame(maxWidth: .infinity, alignment: .leading) }.buttonStyle(.bordered)
        Divider()
        Button { let ids = doc.selection; doc.update_each(ids) { $0.isHole.toggle() } } label: { Label(T("Díra ⇄ těleso", "Hole ⇄ solid"), systemImage: "circle.dashed") }.buttonStyle(.bordered)
        Button { doc.group(doc.selection) } label: { Label(T("Seskupit (sjednotit)", "Group (union)"), systemImage: "square.on.square.dashed") }.buttonStyle(.bordered).keyboardShortcut("g").disabled(doc.selection.count < 2)
        Button { if let id = doc.selection.first, doc.selection.count == 1 { doc.ungroup(id) } } label: { Label(T("Rozdělit skupinu", "Ungroup"), systemImage: "square.split.2x2") }.buttonStyle(.bordered).keyboardShortcut("g", modifiers: [.command, .shift])
            .disabled(!(doc.selection.count == 1 && doc.selection.first.flatMap { doc.shape($0)?.children } != nil))
        Button { doc.duplicate() } label: { Label(T("Duplikovat", "Duplicate"), systemImage: "plus.square.on.square") }.buttonStyle(.bordered)
        Button(role: .destructive) { doc.remove(doc.selection) } label: { Label(T("Smazat", "Delete"), systemImage: "trash") }.buttonStyle(.bordered).keyboardShortcut(.delete, modifiers: [])
        Divider()
        Button { Project.saveDialog() } label: { Label(T("Uložit .cad3D", "Save .cad3D"), systemImage: "externaldrive") }.buttonStyle(.bordered)
        Button { Project.openDialog() } label: { Label(T("Otevřít .cad3D", "Open .cad3D"), systemImage: "folder.badge.gearshape") }.buttonStyle(.bordered)
        Button { export() } label: { Label("Export STL", systemImage: "square.and.arrow.up") }.buttonStyle(.bordered)
        Button { doc.clear() } label: { Label(T("Nový", "New"), systemImage: "doc") }.buttonStyle(.bordered)
    }.padding(10) } }
    func icon(_ k: ShapeKind) -> String { switch k { case .box: "cube"; case .sphere: "circle"; case .cylinder: "cylinder"; case .cone: "triangle"; case .torus: "circle.dotted"; case .pyramid: "pyramid"; default: "square.stack.3d.up" } }
    func export() { let p = NSSavePanel(); p.nameFieldStringValue = "model.stl"; p.allowedContentTypes = [UTType(filenameExtension: "stl")!]
        if p.runModal() == .OK, let u = p.url { try? Geometry.stl(Geometry.evaluate(doc.shapes, showHoles: false)).write(to: u) } }
}
