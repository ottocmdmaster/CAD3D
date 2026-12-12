import SwiftUI
import UniformTypeIdentifiers

@main struct Vertex 3DMobileApp: App {
    @AppStorage("lang") var lang = Lang.defaultCode
    var body: some Scene { WindowGroup { RootView().id(lang) } }
}

let cad3dType = UTType("cz.otto.cad3d.project") ?? .json
let stlType = UTType(filenameExtension: "stl") ?? .data

struct BlobDoc: FileDocument {
    static var readableContentTypes: [UTType] { [.data, .json, cad3dType, stlType] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

enum Sheet: String, Identifiable { case shapes, props, claude, settings, library; var id: String { rawValue } }
enum FileJob { case openProject, importSTL }
enum ExportJob { case project, stl }

struct RootView: View {
    @ObservedObject var doc = Document.shared
    @ObservedObject var touch = TouchState.shared
    @Environment(\.horizontalSizeClass) var hsc
    @State private var sheet: Sheet?
    @State private var side: Sheet = .props
    @State private var job: FileJob?; @State private var showImporter = false
    @State private var exportJob: ExportJob = .project; @State private var showExporter = false; @State private var exportData = Data()
    @State private var message: String?

    var body: some View {
        Group {
            if hsc == .regular {
                HStack(spacing: 0) {
                    viewport
                    Divider()
                    VStack(spacing: 0) {
                        Picker("", selection: $side) { Text(T("Vlastnosti", "Properties")).tag(Sheet.props); Text("Claude").tag(Sheet.claude) }.pickerStyle(.segmented).padding(8)
                        if side == .claude { ChatPanel() } else { Inspector(doc: doc) }
                    }.frame(width: 360)
                }
            } else { viewport }
        }
        .sheet(item: $sheet) { s in
            NavigationStack { Group { switch s { case .shapes: ShapesSheet(doc: doc, close: { sheet = nil }); case .props: Inspector(doc: doc); case .claude: ChatPanel(); case .settings: SettingsView(); case .library: LibrarySheet(close: { sheet = nil }, addFile: { sheet = nil; job = .importSTL; showImporter = true }) } }
                .navigationTitle(title(s)).navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .confirmationAction) { Button(T("Hotovo", "Done")) { sheet = nil } } } }
                .presentationDetents(s == .shapes ? [.medium] : s == .library ? [.large] : [.medium, .large])
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: job == .importSTL ? [stlType, .data] : [cad3dType, .json, .data]) { r in
            guard case .success(let u) = r else { return }
            if job == .importSTL { LocalStore.shared.addExternal(u); sheet = .library; return }
            let ok = u.startAccessingSecurityScopedResource(); defer { if ok { u.stopAccessingSecurityScopedResource() } }
            guard let d = try? Data(contentsOf: u) else { message = T("Soubor nelze načíst", "Cannot open file"); return }
            if job == .importSTL { if let m = Geometry.importSTL(d, scale: 1, at: Vec3()) { var s = Shape(name: u.deletingPathExtension().lastPathComponent, kind: .box); s.mesh = m; doc.add(s); ViewportController.shared.setCamera(preset: "iso") } else { message = T("Neplatné STL", "Invalid STL") } }
            else if let f = Project.decode(d) { Project.apply(f) } else { message = T("Soubor nelze načíst", "Cannot open file") } }
        .fileExporter(isPresented: $showExporter, document: BlobDoc(data: exportData), contentType: exportJob == .project ? cad3dType : stlType, defaultFilename: exportJob == .project ? "projekt" : "model") { _ in }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("OK") {} }
        .onAppear {
            LocalStore.shared.sync()
#if DEBUG
            if CommandLine.arguments.contains("-demo") { _ = CommandExecutor.run(["ops": [["op": "add", "kind": "box", "size": [60, 40, 10], "color": "#8B5A2B"], ["op": "add", "kind": "cylinder", "position": [0, 0, -1], "size": [16, 16, 14], "hole": true], ["op": "add", "kind": "sphere", "position": [20, 0, 10], "size": [20, 20, 20], "color": "#3B82F6"]]]); if let id = Document.shared.shapes.last?.id { Document.shared.selection = [id] } }
            if CommandLine.arguments.contains("-library") { sheet = .library }
#endif
            ViewportController.shared.setCamera(preset: "iso") }
    }

    func title(_ s: Sheet) -> String { switch s { case .shapes: T("Přidat tvar", "Add shape"); case .props: T("Vlastnosti", "Properties"); case .claude: "Claude"; case .settings: T("Nastavení", "Settings"); case .library: T("Knihovna", "Library") } }

    var viewport: some View {
        ZStack {
            ViewportView(doc: doc).ignoresSafeArea(edges: .bottom)
            VStack(spacing: 0) { topBar; Spacer(); actionBar }
        }
    }

    var topBar: some View {
        HStack(spacing: 8) {
            Menu { fileMenu } label: { bar("ellipsis.circle") }
            Button { doc.undo() } label: { bar("arrow.uturn.backward") }
            Button { doc.redo() } label: { bar("arrow.uturn.forward") }
            Menu { ForEach(["iso", "front", "right", "left", "back", "top"], id: \.self) { p in Button(p) { ViewportController.shared.setCamera(preset: p) } } } label: { bar("camera.viewfinder") }
            Spacer()
            if hsc != .regular {
                Button { sheet = .props } label: { bar("slider.horizontal.3") }
                Button { sheet = .claude } label: { bar("sparkles") }
            }
        }.padding(8)
    }

    @ViewBuilder var fileMenu: some View {
        Button { doc.clear() } label: { Label(T("Nový", "New"), systemImage: "doc") }
        Button { job = .openProject; showImporter = true } label: { Label(T("Otevřít .cad3D", "Open .cad3D"), systemImage: "folder") }
        Button { if let d = try? Project.data() { exportData = d; exportJob = .project; showExporter = true } } label: { Label(T("Uložit .cad3D", "Save .cad3D"), systemImage: "externaldrive") }
        Button { sheet = .library } label: { Label(T("Knihovna (modely v zařízení)", "Library (models on device)"), systemImage: "folder") }
        Button { exportData = Geometry.stl(Geometry.evaluate(doc.shapes, showHoles: false)); exportJob = .stl; showExporter = true } label: { Label("Export STL", systemImage: "square.and.arrow.up") }
        Toggle(T("Zobrazit díry", "Show holes"), isOn: $doc.showHoles)
        Button { sheet = .settings } label: { Label(T("Nastavení (Claude, jazyk)", "Settings (Claude, language)"), systemImage: "gearshape") }
    }

    var actionBar: some View {
        ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 8) {
            Button { sheet = .shapes } label: { chip("plus", T("Tvar", "Shape")) }
            Button { touch.multi.toggle() } label: { chip(touch.multi ? "checkmark.circle.fill" : "checkmark.circle", T("Více", "Multi")) }
            Button { doc.update_each(doc.selection) { $0.isHole.toggle() } } label: { chip("circle.dashed", T("Díra", "Hole")) }.disabled(doc.selection.isEmpty)
            Button { doc.group(doc.selection) } label: { chip("square.on.square.dashed", T("Seskupit", "Group")) }.disabled(doc.selection.count < 2)
            Button { if let id = doc.selection.first, doc.selection.count == 1 { doc.ungroup(id) } } label: { chip("square.split.2x2", T("Rozdělit", "Ungroup")) }
                .disabled(!(doc.selection.count == 1 && doc.selection.first.flatMap { doc.shape($0)?.children } != nil))
            Button { doc.duplicate() } label: { chip("plus.square.on.square", T("Duplikovat", "Duplicate")) }.disabled(doc.selection.isEmpty)
            Button(role: .destructive) { doc.remove(doc.selection) } label: { chip("trash", T("Smazat", "Delete")) }.disabled(doc.selection.isEmpty)
        }.padding(.horizontal, 8).padding(.bottom, 8) }
    }

    func bar(_ icon: String) -> some View { Image(systemName: icon).font(.title3).frame(width: 40, height: 40).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10)) }
    func chip(_ icon: String, _ text: String) -> some View { Label(text, systemImage: icon).font(.callout).padding(.horizontal, 12).padding(.vertical, 9).background(.regularMaterial, in: Capsule()) }
}

struct ShapesSheet: View { @ObservedObject var doc: Document; var close: () -> Void
    var body: some View { ScrollView { LazyVGrid(columns: [GridItem(.adaptive(minimum: 100))], spacing: 12) {
        ForEach(ShapeKind.allCases.filter { $0 != .text }, id: \.self) { k in
            Button { doc.add(Shape(name: k.rawValue, kind: k, size: Vec3(20, 20, 20))); close() } label: { VStack { Image(systemName: icon(k)).font(.largeTitle); Text(k.rawValue.capitalized).font(.caption) }.frame(maxWidth: .infinity, minHeight: 80).background(.quaternary, in: RoundedRectangle(cornerRadius: 12)) } }
        Button { doc.add(Shape(name: "text", kind: .text, size: Vec3(20, 20, 4), text: "Text")); close() } label: { VStack { Image(systemName: "textformat").font(.largeTitle); Text("Text").font(.caption) }.frame(maxWidth: .infinity, minHeight: 80).background(.quaternary, in: RoundedRectangle(cornerRadius: 12)) }
    }.padding() } }
    func icon(_ k: ShapeKind) -> String { switch k { case .box: "cube"; case .sphere: "circle"; case .cylinder: "cylinder"; case .cone: "triangle"; case .torus: "circle.dotted"; case .pyramid: "pyramid"; default: "square.stack.3d.up" } }
}

struct ChatPanel: View {
    @ObservedObject var chat = ChatModel.shared; @State private var text = ""; @State private var showLogin = false
    var body: some View { VStack(spacing: 0) {
        ScrollViewReader { sp in ScrollView { LazyVStack(alignment: .leading, spacing: 8) {
            ForEach(chat.msgs) { m in bubble(m).id(m.id) } }.padding(10) }
            .onChange(of: chat.msgs.count) { _, _ in if let l = chat.msgs.last { withAnimation { sp.scrollTo(l.id, anchor: .bottom) } } } }
        Divider()
        HStack { TextField(T("Zpráva pro Claude…", "Message to Claude…"), text: $text, axis: .vertical).lineLimit(1...4).textFieldStyle(.roundedBorder).onSubmit(send)
            if chat.busy { ProgressView() } else { Button(action: send) { Image(systemName: "arrow.up.circle.fill").font(.title) }.disabled(text.isEmpty) } }.padding(8)
    }
    .sheet(isPresented: $showLogin) { NavigationStack { LoginView(done: { showLogin = false }).navigationTitle("Login").navigationBarTitleDisplayMode(.inline) }.presentationDetents([.medium, .large]) } }
    func send() { let t = text.trimmingCharacters(in: .whitespacesAndNewlines); guard !t.isEmpty else { return }; text = ""
        if t == "/login" { showLogin = true; return }
        if t == "/logout" { KeyStore.key = nil; chat.msgs.append(.init(role: "info", text: T("Odhlášeno.", "Logged out."))); return }
        if KeyStore.key?.isEmpty ?? true { showLogin = true; chat.msgs.append(.init(role: "info", text: T("Nejdřív se přihlas.", "Please log in first."))); return }
        chat.send(t) }
    @ViewBuilder func bubble(_ m: ChatModel.Msg) -> some View {
        switch m.role {
        case "user": HStack { Spacer(minLength: 40); Text(m.text).padding(10).background(Color.accentColor.opacity(0.2), in: RoundedRectangle(cornerRadius: 12)) }
        case "assistant": HStack { Text(m.text).padding(10).background(.quaternary, in: RoundedRectangle(cornerRadius: 12)); Spacer(minLength: 40) }
        default: Text(m.text).font(.caption).foregroundStyle(.secondary) } }
}

struct SettingsView: View {
    @State private var icloud = CloudSync.enabled
    @State private var key = KeyStore.key ?? ""; @AppStorage("model") var model = ChatModel.models[0].0
    var body: some View { Form {
        Section("Claude") {
            NavigationLink { LoginView(done: {}) } label: { Label(KeyStore.key?.isEmpty == false ? T("Přihlášen (změnit / odhlásit)", "Logged in (change / log out)") : T("Přihlásit se (/login)", "Log in (/login)"), systemImage: "person.crop.circle") }
            Picker(T("Model", "Model"), selection: $model) { ForEach(ChatModel.models, id: \.0) { Text($0.1).tag($0.0) } }
        }
        Section("iCloud") { Toggle(T("Přenos modelů přes iCloud Drive", "Transfer models via iCloud Drive"), isOn: $icloud).onChange(of: icloud) { _, v in CloudSync.enabled = v; if v { LocalStore.shared.sync() } }
            Text(T("Modely zůstávají ve složce cad3D v zařízení; iCloud je jen kopíruje do iCloud Drive → Vertex 3D, odkud se objeví na Macu v ~/Documents/cad3D.", "Models stay in the cad3D folder on the device; iCloud only copies them to iCloud Drive → Vertex 3D, from where they appear on the Mac in ~/Documents/cad3D.")).font(.caption).foregroundStyle(.secondary) }
        Section { LanguagePicker() }
    } }
}

/// Menu přihlášení ve stylu `claude` /login
struct LoginView: View {
    var done: () -> Void
    @Environment(\.openURL) var openURL
    @State private var step = 0; @State private var key = ""; @State private var sel = 1; @State private var note: String?
    @State private var loggedIn = KeyStore.key?.isEmpty == false
    let items = [("Claude account with subscription", "Individual, Team, or Enterprise"), ("Anthropic Console account", "API usage billing"), ("3rd-party platform", "Bedrock, Microsoft Foundry, Google Vertex AI")]
    var body: some View { Group { if step == 1 { consoleStep } else { menu } }.font(.system(.body, design: .monospaced)) }

    var menu: some View { ScrollView { VStack(alignment: .leading, spacing: 14) {
        Text("Login").bold()
        Text("Claude Code can be used with your Claude subscription or billed based on API usage through your Console account.").foregroundStyle(.secondary)
        Text("Select login method:")
        VStack(alignment: .leading, spacing: 10) { ForEach(0..<3, id: \.self) { i in
            Button { sel = i + 1; choose(i + 1) } label: { HStack(alignment: .top, spacing: 6) {
                Text(sel == i + 1 ? "❯" : " ").foregroundStyle(.orange)
                (Text("\(i + 1). \(items[i].0)").foregroundColor(sel == i + 1 ? .orange : .primary) + Text(" · \(items[i].1)").foregroundColor(.secondary)).multilineTextAlignment(.leading) } }.buttonStyle(.plain) } }
        if let n = note { Text(n).font(.system(.callout, design: .monospaced)).foregroundStyle(.red) }
        if loggedIn { Button(role: .destructive) { KeyStore.key = nil; loggedIn = false; note = nil } label: { Text("/logout") }.padding(.top, 8) }
        Text("tap to select").foregroundStyle(.secondary).font(.caption)
    }.padding() } }

    func choose(_ n: Int) { switch n {
        case 1: note = T("Přihlášení předplatným (Claude account) je povolené jen v Claude Code, ne v cizích appkách. Použij volbu 2.", "Subscription login is only allowed in Claude Code, not in third-party apps. Use option 2.")
        case 2: note = nil; step = 1
        default: note = T("Bedrock / Foundry / Vertex AI zatím appka nepodporuje. Použij volbu 2.", "Bedrock / Foundry / Vertex AI are not supported by the app yet. Use option 2.") } }

    var consoleStep: some View { ScrollView { VStack(alignment: .leading, spacing: 14) {
        Text("Anthropic Console account").bold(); Text("API usage billing").foregroundStyle(.secondary)
        Button { openURL(URL(string: "https://console.anthropic.com/settings/keys")!) } label: { Label("1. Open the API keys page", systemImage: "safari") }
        SecureField("2. sk-ant-…", text: $key).textFieldStyle(.roundedBorder).textInputAutocapitalization(.never).autocorrectionDisabled()
        Button { KeyStore.key = key.trimmingCharacters(in: .whitespacesAndNewlines); ChatModel.shared.msgs.append(.init(role: "info", text: T("Přihlášeno přes Anthropic Console.", "Logged in via Anthropic Console."))); loggedIn = true; done(); step = 0 } label: { Label("3. Log in", systemImage: "checkmark.circle") }.disabled(key.count < 20)
        Button { step = 0 } label: { Text("‹ esc").foregroundStyle(.secondary) }
        Text(T("Klíč se ukládá jen do Keychainu zařízení a posílá se pouze na api.anthropic.com.", "The key is stored only in this device's Keychain and sent only to api.anthropic.com.")).font(.caption).foregroundStyle(.secondary)
    }.padding() } }
}
