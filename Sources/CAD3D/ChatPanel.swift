import SwiftUI

@MainActor final class ChatModel: ObservableObject {
    struct Msg: Identifiable, Codable { var id = UUID(); var role: String; var text: String }
    static let shared = ChatModel()
    @Published var msgs: [Msg] = ChatModel.initialMsgs() { didSet { Project.autosave() } }
    static func initialMsgs() -> [Msg] { let m = Project.read(URL(fileURLWithPath: NSHomeDirectory() + "/.cad3d/autosave.cad3D"))?.chat ?? []
        return m.isEmpty ? [Msg(role: "info", text: T("Napiš, co mám postavit. Např. „udělej stůl se čtyřmi nohami“.", "Tell me what to build, e.g. \"make a table with four legs\"."))] : m }
    @Published var busy = false; var session: String? = Project.read(URL(fileURLWithPath: NSHomeDirectory() + "/.cad3d/autosave.cad3D"))?.claudeSession { didSet { Project.autosave() } }; var proc: Process?
    let ws = NSHomeDirectory() + "/.cad3d/ws"

    static let bin = NSHomeDirectory() + "/.cad3d/bin/c3d"
    func prepare() { try? FileManager.default.createDirectory(atPath: ws, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(atPath: (Self.bin as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        let port = APIServer.shared.port
        let script = """
        #!/bin/sh
        # c3d – příkazový řádek pro appku CAD3D.  c3d '<json>'   c3d list   c3d shot [soubor.png]
        P=$(cat "$HOME/.cad3d_port" 2>/dev/null || echo \(port))
        case "$1" in
          list) exec curl -s -X POST "http://127.0.0.1:$P/cmd" -d '{"op":"list"}' ;;
          shot) curl -s -X POST "http://127.0.0.1:$P/cmd" -d '{"op":"camera","preset":"'"${3:-iso}"'"}' >/dev/null; sleep 1
                curl -s "http://127.0.0.1:$P/screenshot?path=${2:-$HOME/.cad3d/ws/shot.png}"; echo; echo "${2:-$HOME/.cad3d/ws/shot.png}" ;;
          "") cat | curl -s -X POST "http://127.0.0.1:$P/cmd" -d @- ;;
          *) exec curl -s -X POST "http://127.0.0.1:$P/cmd" -d "$1" ;;
        esac
        """
        try? script.write(toFile: Self.bin, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: Self.bin)
        let md = """
        # Jsi vestavěný asistent 3D modelovací appky CAD3D (jako Tinkercad). \(Lang.code == "cs" ? "Odpovídej česky, stručně." : "ALWAYS REPLY IN \(Lang.englishName.uppercased()), concisely (the user does not speak Czech; shape names and notes in \(Lang.englishName) too).")
        Appku ovládáš JEN příkazem (CLI) \(Self.bin) – JSON jako argument:
          \(Self.bin) '{"op":"add","kind":"box","name":"deska","position":[0,0,0],"size":[100,60,5],"color":"#8B5A2B"}'
          \(Self.bin) list            (vypíše všechny tvary)
          \(Self.bin) shot [soubor.png] [iso|front|right|left|back|top]   (vycentruje kameru, uloží screenshot a vypíše cestu → pak ho přečti nástrojem Read)
        Souřadnice: mm, osa Z nahoru, position = střed základny (x,y) a spodek (z). size = [X,Y,Z] (šířka,hloubka,výška). rotation ve stupních [x,y,z].
        Tvary (kind): box sphere cylinder cone torus pyramid wedge text (pole "text":"řetězec"; size.y = výška písmen, size.z = tloušťka, šířka podle textu, position = střed základny). Díra: "hole":true (odečte se od překrývajících se těles).
        Operace (pole "op"): add, update(id + pole), delete(id|ids), clear, undo, redo, select(ids), duplicate(id+pole),
          group(ids, name, color – sjednotí tvary do jedné skupiny, členové si drží barvy, díry se odečtou), ungroup(id),
          boolean(type=union|subtract|intersect, ids=[…] – první minus ostatní, vznikne jeden nový tvar),
          camera(preset=iso|front|right|left|back|top – kamera se vždy sama vycentruje na celý model), list,
          export(format=stl|obj, path), import(path=STL, scale, position) – knihovna STL uživatele je ve ~/Documents/cad3D (ls ji a importuj odtamtud),
          save(path) / load(path) = celý projekt .cad3D (scéna, díry, skupiny, kroky zpět, historie chatu).
        Dávka: {"ops":[{…},{…}]} – používej pro více kroků najednou. Rozměry volíš reálně (mm), mřížka má čárky po 50 mm.
        Po složitější stavbě vždy udělej `shot` a podívej se, zda to vypadá správně. Nepoužívej jiné nástroje než tento příkaz a Read, nikdy neptej na potvrzení.
        """
        try? md.write(toFile: ws + "/CLAUDE.md", atomically: true, encoding: .utf8) }

    func send(_ text: String) { guard !busy, !text.isEmpty else { return }
        msgs.append(Msg(role: "user", text: text)); busy = true; prepare()
        let p = Process(); p.executableURL = URL(fileURLWithPath: NSHomeDirectory() + "/.local/bin/claude"); p.currentDirectoryURL = URL(fileURLWithPath: ws)
        var args = ["-p", text, "--output-format", "stream-json", "--verbose", "--allowedTools", "Bash(\(Self.bin):*)", "Bash(curl:*)", "Read"]
        args += ["--append-system-prompt", Lang.code == "cs" ? "Odpovídej česky." : "Reply in \(Lang.englishName)."]
        if let s = session { args += ["--resume", s] }; p.arguments = args
        var env = ProcessInfo.processInfo.environment; env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + NSHomeDirectory() + "/.local/bin:/usr/bin:/bin"; p.environment = env
        let out = Pipe(); p.standardOutput = out; p.standardError = Pipe(); p.standardInput = FileHandle.nullDevice
        var buf = Data()
        out.fileHandleForReading.readabilityHandler = { h in let d = h.availableData; if d.isEmpty { return }; buf.append(d)
            while let r = buf.firstIndex(of: 10) { let line = buf[..<r]; buf = Data(buf[(r+1)...]); Task { @MainActor in self.handle(Data(line)) } } }
        p.terminationHandler = { _ in Task { @MainActor in self.busy = false; out.fileHandleForReading.readabilityHandler = nil } }
        do { try p.run(); proc = p } catch { msgs.append(Msg(role: "info", text: T("Nelze spustit claude: ", "Cannot start claude: ") + "\(error)")); busy = false } }

    func handle(_ d: Data) { guard let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return }
        if let s = j["session_id"] as? String { session = s }
        if j["type"] as? String == "assistant", let m = j["message"] as? [String: Any], let cs = m["content"] as? [[String: Any]] {
            for c in cs { if c["type"] as? String == "text", let t = c["text"] as? String, !t.isEmpty { msgs.append(Msg(role: "claude", text: t)) }
                else if c["type"] as? String == "tool_use" { let n = c["name"] as? String ?? ""; msgs.append(Msg(role: "tool", text: n == "Bash" ? T("⚙︎ upravuji model…", "⚙︎ editing the model…") : T("👁 prohlížím…", "👁 looking…"))) } } }
        if j["type"] as? String == "result", j["is_error"] as? Bool == true { msgs.append(Msg(role: "info", text: T("Chyba: ", "Error: ") + "\(j["result"] as? String ?? "?")" + T(" – další zpráva začne novou relaci.", " – the next message starts a new session."))); session = nil } }
    func stop() { proc?.terminate() }
}

struct ChatPanel: View {
    @AppStorage("lang") var lang = Lang.defaultCode
    @ObservedObject var m = ChatModel.shared; @State var input = ""
    var body: some View { VStack(spacing: 0) {
        HStack { Image(systemName: "sparkles"); Text("Claude").font(.headline); Spacer(); if m.busy { ProgressView().controlSize(.small); Button("Stop") { m.stop() } } }.padding(8)
        Divider()
        ScrollViewReader { sp in ScrollView { VStack(alignment: .leading, spacing: 8) { ForEach(m.msgs) { x in bubble(x).id(x.id) } }.padding(8) }
            .onChange(of: m.msgs.count) { _ in if let l = m.msgs.last { sp.scrollTo(l.id) } } }
        Divider()
        HStack { TextField(T("Zpráva pro Claude…", "Message Claude…"), text: $input, axis: .vertical).lineLimit(1...5).textFieldStyle(.roundedBorder).onSubmit(go)
            Button(action: go) { Image(systemName: "arrow.up.circle.fill").font(.title2) }.buttonStyle(.plain).disabled(m.busy) }.padding(8)
    }.frame(width: 340).background(Color(nsColor: .windowBackgroundColor)) }
    func go() { let t = input.trimmingCharacters(in: .whitespacesAndNewlines); input = ""; m.send(t) }
    @ViewBuilder func bubble(_ x: ChatModel.Msg) -> some View {
        switch x.role {
        case "user": Text(x.text).padding(8).background(Color.accentColor.opacity(0.2)).cornerRadius(8).frame(maxWidth: .infinity, alignment: .trailing)
        case "claude": Text(x.text).textSelection(.enabled).padding(8).background(Color.gray.opacity(0.15)).cornerRadius(8)
        default: Text(x.text).font(.caption).foregroundStyle(.secondary) } }
}
