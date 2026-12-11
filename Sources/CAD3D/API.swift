import Foundation
import Network

enum CommandExecutor {
    static func vec(_ a: Any?) -> Vec3? { guard let a = a as? [Any], a.count == 3 else { return nil }
        let d = a.compactMap { ($0 as? NSNumber)?.doubleValue }; return d.count == 3 ? Vec3(d[0], d[1], d[2]) : nil }
    static func describe(_ s: Shape) -> [String: Any] {
        ["id": s.id, "name": s.name, "kind": s.kind.rawValue, "position": [s.position.x, s.position.y, s.position.z], "size": [s.size.x, s.size.y, s.size.z],
         "rotation": [s.rotation.x, s.rotation.y, s.rotation.z], "color": s.color, "hole": s.isHole, "merged": s.mesh != nil] }
    @MainActor static func apply(_ j: [String: Any], to s: inout Shape) {
        if let v = j["name"] as? String { s.name = v }; if let v = vec(j["position"]) { s.position = v }; if let v = vec(j["size"]) { s.size = v }
        if let v = vec(j["rotation"]) { s.rotation = v }; if let v = j["color"] as? String { s.setColor(v) }; if let v = j["hole"] as? Bool { s.isHole = v }
        if let v = j["sides"] as? Int { s.sides = v }; if let v = j["text"] as? String { s.text = v } }
    @MainActor static func run(_ j: [String: Any]) -> [String: Any] {
        let d = Document.shared
        if let ops = j["ops"] as? [[String: Any]] { return ["results": ops.map { run($0) }] }
        switch j["op"] as? String ?? "" {
        case "add": guard let k = ShapeKind(rawValue: j["kind"] as? String ?? "") else { return ["error": "kind: \(ShapeKind.allCases.map(\.rawValue))"] }
            var s = Shape(name: j["name"] as? String ?? k.rawValue, kind: k); apply(j, to: &s); d.add(s); return ["ok": true, "id": s.id]
        case "update": guard let id = j["id"] as? String, d.shape(id) != nil else { return ["error": "neznámé id"] }
            d.update(id) { apply(j, to: &$0) }; return ["ok": true]
        case "delete": guard let ids = (j["ids"] as? [String]) ?? (j["id"] as? String).map({ [$0] }) else { return ["error": "id/ids"] }
            d.remove(Set(ids)); return ["ok": true]
        case "clear": d.clear(); return ["ok": true]
        case "undo": d.undo(); return ["ok": true]
        case "redo": d.redo(); return ["ok": true]
        case "select": d.selection = Set(j["ids"] as? [String] ?? []); return ["ok": true]
        case "duplicate": guard let id = j["id"] as? String, var c = d.shape(id) else { return ["error": "id"] }
            c.id = String(UUID().uuidString.prefix(6)).lowercased(); apply(j, to: &c); d.add(c); return ["ok": true, "id": c.id]
        case "boolean": guard let op = BooleanOp(rawValue: j["type"] as? String ?? ""), let ids = j["ids"] as? [String], ids.count >= 2 else { return ["error": "type=union|subtract|intersect, ids>=2 (první minus ostatní)"] }
            let ss = ids.compactMap { d.shape($0) }; guard ss.count == ids.count else { return ["error": "neznámé id"] }
            var m = Geometry.mesh(for: ss[0]); for s in ss.dropFirst() { m = Geometry.boolean(op, m, Geometry.mesh(for: s)) }
            var r = ss[0]; r.mesh = m; r.name = j["name"] as? String ?? op.rawValue; r.id = String(UUID().uuidString.prefix(6)).lowercased(); r.isHole = false
            d.checkpoint(); d.shapes.removeAll { ids.contains($0.id) }; d.shapes.append(r); d.selection = [r.id]; return ["ok": true, "id": r.id, "triangles": m.indices.count / 3]
        case "group": guard let ids = j["ids"] as? [String], let id = d.group(Set(ids), name: j["name"] as? String) else { return ["error": "ids: aspoň 2 platná id"] }
            if let c = j["color"] as? String { d.update(id) { $0.setColor(c) } }; return ["ok": true, "id": id]  // bez "color" si členové drží vlastní barvy
        case "ungroup": guard let id = j["id"] as? String, d.shape(id)?.children != nil else { return ["error": "id skupiny"] }
            d.ungroup(id); return ["ok": true, "ids": Array(d.selection)]
        case "ask": ChatModel.shared.send(j["text"] as? String ?? ""); return ["ok": true]   // test: pošle zprávu do panelu Claude
        case "camera": ViewportController.shared.setCamera(preset: j["preset"] as? String ?? "iso"); return ["ok": true]
        case "list": return ["shapes": d.shapes.map(describe), "selection": Array(d.selection)]
        case "export": let items = Geometry.evaluate(d.shapes, showHoles: false); let fmt = j["format"] as? String ?? "stl"
            let path = (j["path"] as? String).map { NSString(string: $0).expandingTildeInPath } ?? NSHomeDirectory() + "/Desktop/model.\(fmt)"
            do { try (fmt == "obj" ? Geometry.obj(items) : Geometry.stl(items)).write(to: URL(fileURLWithPath: path)); return ["ok": true, "path": path] } catch { return ["error": "\(error)"] }
        case "import": let p = NSString(string: j["path"] as? String ?? "").expandingTildeInPath
            guard let data = FileManager.default.contents(atPath: p), let m = Geometry.importSTL(data, scale: (j["scale"] as? NSNumber)?.doubleValue ?? 1, at: vec(j["position"]) ?? Vec3()) else { return ["error": "nelze načíst STL"] }
            var s = Shape(name: j["name"] as? String ?? (p as NSString).lastPathComponent, kind: .box); s.mesh = m; if let c = j["color"] as? String { s.color = c }; d.add(s); return ["ok": true, "id": s.id]
        case "save": let p = NSString(string: j["path"] as? String ?? "~/projekt.cad3D").expandingTildeInPath
            do { try Project.save(to: URL(fileURLWithPath: p)); return ["ok": true, "path": p] } catch { return ["error": "\(error)"] }
        case "load": let p = NSString(string: j["path"] as? String ?? "").expandingTildeInPath
            return Project.load(from: URL(fileURLWithPath: p)) ? ["ok": true] : ["error": "nelze načíst"]
        default: return ["error": "neznámé op. Platné: add update delete clear undo redo select duplicate boolean group ungroup camera list export save load import"] } }
}

/// API běží na soukromém Unix socketu ~/.cad3d/cad3d.sock (oprávnění jen pro tvého uživatele) – žádný síťový port, nedostane se k němu prohlížeč ani jiný počítač.
final class APIServer { static let shared = APIServer(); private var listener: NWListener?
    static let dir = NSHomeDirectory() + "/.cad3d"; static let socketPath = dir + "/cad3d.sock"
    func start() {
        let fm = FileManager.default
        try? fm.createDirectory(atPath: Self.dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: Self.dir)
        try? fm.removeItem(atPath: Self.socketPath)
        let params = NWParameters.tcp; params.requiredLocalEndpoint = NWEndpoint.unix(path: Self.socketPath)
        guard let l = try? NWListener(using: params) else { print("CAD3D: nelze otevřít socket"); return }
        listener = l
        l.stateUpdateHandler = { st in if case .ready = st { chmod(APIServer.socketPath, 0o600) } }
        l.newConnectionHandler = { [weak self] c in c.start(queue: .global()); self?.read(c, Data()) }; l.start(queue: .global()) }
    private func read(_ c: NWConnection, _ buf: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, done, err in
            var b = buf; if let data { b.append(data) }
            if let r = b.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: b[..<r.lowerBound], as: UTF8.self); let cl = head.lowercased().components(separatedBy: "content-length:").dropFirst().first.flatMap { Int($0.prefix { !$0.isNewline }.trimmingCharacters(in: .whitespaces)) } ?? 0
                let body = b[r.upperBound...]
                if body.count >= cl { self?.handle(c, head, Data(body.prefix(cl))); return } }
            if done || err != nil { c.cancel() } else { self?.read(c, b) } } }
    private func send(_ c: NWConnection, _ code: Int, _ type: String, _ body: Data) {
        var h = Data("HTTP/1.1 \(code) OK\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n".utf8); h.append(body)
        c.send(content: h, completion: .contentProcessed { _ in c.cancel() }) }
    private func handle(_ c: NWConnection, _ head: String, _ body: Data) {
        let line = head.components(separatedBy: "\r\n")[0].split(separator: " "); let path = line.count > 1 ? String(line[1]) : "/"
        Task { @MainActor in
            if path.hasPrefix("/screenshot") { let png = ViewportController.shared.snapshotPNG(width: 1000, height: 700)
                if let q = path.split(separator: "?").dropFirst().first, q.hasPrefix("path="), let png { let p = String(q.dropFirst(5)); try? png.write(to: URL(fileURLWithPath: p)); self.send(c, 200, "application/json", Data("{\"ok\":true}".utf8)) }
                else { self.send(c, 200, "image/png", png ?? Data()) }; return }
            var j = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
            if path.hasPrefix("/scene") { j = ["op": "list"] }
            let out = CommandExecutor.run(j); let data = (try? JSONSerialization.data(withJSONObject: out)) ?? Data("{}".utf8)
            self.send(c, 200, "application/json", data) } }
}
