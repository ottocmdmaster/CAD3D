import SwiftUI
import Security
import ImageIO
import UniformTypeIdentifiers
#if APPSTORE || os(iOS)

/// API klíč jen v Keychainu zařízení; posílá se výhradně na api.anthropic.com.
enum KeyStore {
    private static let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "cz.otto.cad3d", kSecAttrAccount as String: "anthropic-api-key"]
    static var key: String? {
        get { var r: AnyObject?; var query = q; query[kSecReturnData as String] = true
            guard SecItemCopyMatching(query as CFDictionary, &r) == errSecSuccess, let d = r as? Data else { return nil }; return String(data: d, encoding: .utf8) }
        set { SecItemDelete(q as CFDictionary); guard let v = newValue, !v.isEmpty else { return }
            var add = q; add[kSecValueData as String] = Data(v.utf8); add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly; SecItemAdd(add as CFDictionary, nil) } }
}

/// Asistent Claude v appce pro iPhone/iPad: Messages API s nástrojem `cad3d` (JSON operace) a `screenshot`.
@MainActor final class ChatModel: ObservableObject {
    struct Msg: Identifiable, Codable { var id = UUID(); var role: String; var text: String }
    static let shared = ChatModel()
    @Published var msgs: [Msg] = ChatModel.initialMsgs() { didSet { Project.autosave() } }
    @Published var busy = false
    var session: String? = nil   // jen kvůli kompatibilitě formátu .cad3D (claude CLI relace)
    static let models = [("claude-sonnet-5-5", "Sonnet 5.5"), ("claude-opus-5-5", "Opus 5.5"), ("claude-haiku-5-5", "Haiku 5.5")]
    static func initialMsgs() -> [Msg] { let m = Project.read(Project.autosaveURL)?.chat ?? []
        return m.isEmpty ? [Msg(role: "info", text: T("Napiš, co mám postavit. Např. „udělej stůl se čtyřmi nohami“.", "Tell me what to build, e.g. \"make a table with four legs\"."))] : m }

    var system: String { """
    You are the built-in assistant of the 3D modelling app Vertex 3D (like Tinkercad). \(Lang.code == "cs" ? "Odpovídej česky, stručně." : "ALWAYS REPLY IN \(Lang.englishName.uppercased()), concisely.")
    You control the app ONLY with the tool `cad3d` (argument ops = list of JSON operations) and look at the result with the tool `screenshot`.
    Coordinates: mm, Z axis up, position = centre of the base (x,y) and the bottom (z). size = [X,Y,Z] (width, depth, height). rotation in degrees [x,y,z].
    Shapes (kind): box sphere cylinder cone torus pyramid wedge text (field "text"; size.y = letter height, size.z = thickness, position = centre of base). Hole: "hole":true (cuts out of overlapping solids).
    Operations ("op"): add(kind,name,position,size,rotation,color "#RRGGBB",hole,text,sides), update(id + fields), delete(id|ids), clear, undo, redo, select(ids), duplicate(id + fields),
      group(ids,name,color – unions shapes into one group, members keep colours, holes are subtracted), ungroup(id),
      boolean(type=union|subtract|intersect, ids – first minus others, creates one new shape), camera(preset=iso|front|right|left|back|top), list.
    Use several operations in one call. Choose realistic sizes in mm (grid lines every 50 mm). After a more complex build always take a `screenshot` and check it. Never ask for confirmation.
    """ }

    private let tools: [[String: Any]] = [
        ["name": "cad3d", "description": "Run Vertex 3D operations. Returns JSON results (ids of created shapes etc.).",
         "input_schema": ["type": "object", "properties": ["ops": ["type": "array", "items": ["type": "object"], "description": "list of operations, e.g. [{\"op\":\"add\",\"kind\":\"box\",\"size\":[40,40,10]}]"]], "required": ["ops"]]],
        ["name": "screenshot", "description": "Frame the whole model from a preset camera and return an image of the 3D view.",
         "input_schema": ["type": "object", "properties": ["preset": ["type": "string", "enum": ["iso", "front", "right", "left", "back", "top"]]]]]]

    func send(_ text: String) { guard !busy, !text.isEmpty else { return }
        guard let key = KeyStore.key, !key.isEmpty else { msgs.append(Msg(role: "user", text: text)); msgs.append(Msg(role: "info", text: T("Nejdřív v nastavení vlož API klíč Anthropic.", "First enter your Anthropic API key in settings."))); return }
        var conv: [[String: Any]] = msgs.filter { $0.role == "user" || $0.role == "assistant" }.suffix(20).map { ["role": $0.role, "content": $0.text] }
        conv.append(["role": "user", "content": text]); msgs.append(Msg(role: "user", text: text)); busy = true
        let model = UserDefaults.standard.string(forKey: "model") ?? Self.models[0].0
        Task { await run(conv, key: key, model: model); busy = false } }

    private func run(_ start: [[String: Any]], key: String, model: String) async {
        var conv = start
        for _ in 0..<14 {
            let body: [String: Any] = ["model": model, "max_tokens": 4096, "system": system, "tools": tools, "messages": conv]
            var req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!); req.httpMethod = "POST"; req.timeoutInterval = 120
            req.setValue(key, forHTTPHeaderField: "x-api-key"); req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version"); req.setValue("application/json", forHTTPHeaderField: "content-type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
            guard let (data, resp) = try? await URLSession.shared.data(for: req), let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                msgs.append(Msg(role: "info", text: T("Nelze se spojit s Claude (zkontroluj připojení).", "Cannot reach Claude (check your connection)."))); return }
            if (resp as? HTTPURLResponse)?.statusCode != 200 {
                let m = ((j["error"] as? [String: Any])?["message"] as? String) ?? "HTTP \((resp as? HTTPURLResponse)?.statusCode ?? 0)"; msgs.append(Msg(role: "info", text: "⚠️ " + m)); return }
            let content = j["content"] as? [[String: Any]] ?? []; conv.append(["role": "assistant", "content": content])
            var results: [[String: Any]] = []
            for b in content {
                switch b["type"] as? String ?? "" {
                case "text": if let t = b["text"] as? String, !t.isEmpty { msgs.append(Msg(role: "assistant", text: t)) }
                case "tool_use": let id = b["id"] as? String ?? "", input = b["input"] as? [String: Any] ?? [:]
                    if b["name"] as? String == "screenshot" {
                        msgs.append(Msg(role: "info", text: "👁 " + T("prohlížím…", "looking…")))
                        ViewportController.shared.setCamera(preset: input["preset"] as? String ?? "iso"); try? await Task.sleep(nanoseconds: 700_000_000)
                        if let png = Self.shrunkPNG() { results.append(["type": "tool_result", "tool_use_id": id, "content": [["type": "image", "source": ["type": "base64", "media_type": "image/png", "data": png.base64EncodedString()]]]]) }
                        else { results.append(["type": "tool_result", "tool_use_id": id, "content": "screenshot failed", "is_error": true]) }
                    } else {
                        msgs.append(Msg(role: "info", text: "⚙ " + T("upravuji model…", "editing the model…")))
                        let out = CommandExecutor.run(["ops": input["ops"] ?? []]); let s = (try? JSONSerialization.data(withJSONObject: out)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
                        results.append(["type": "tool_result", "tool_use_id": id, "content": s]) }
                default: break } }
            if (j["stop_reason"] as? String) == "tool_use", !results.isEmpty { conv.append(["role": "user", "content": results]) } else { return } }
        msgs.append(Msg(role: "info", text: T("Dosažen limit kroků.", "Step limit reached."))) }

    /// snímek 3D pohledu zmenšený na max. 900 px (šetří tokeny)
    private static func shrunkPNG() -> Data? {
        guard let d = ViewportController.shared.snapshotPNG(width: 0, height: 0), let src = CGImageSourceCreateWithData(d as CFData, nil),
              let img = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 900, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else { return nil }
        let out = NSMutableData(); guard let dst = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dst, img, nil); return CGImageDestinationFinalize(dst) ? out as Data : nil }
}
#endif
