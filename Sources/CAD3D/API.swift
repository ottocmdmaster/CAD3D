#if !APPSTORE
import Foundation
import Network

/// API běží na soukromém Unix socketu ~/.cad3d/cad3d.sock (oprávnění jen pro tvého uživatele) – žádný síťový port, nedostane se k němu prohlížeč ani jiný počítač.
final class APIServer { static let shared = APIServer(); private var listener: NWListener?
    static let dir = NSHomeDirectory() + "/.cad3d"; static let socketPath = dir + "/cad3d.sock"
    func start() {
        let fm = FileManager.default
        try? fm.createDirectory(atPath: Self.dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: Self.dir)
        try? fm.removeItem(atPath: Self.socketPath)
        let params = NWParameters.tcp; params.requiredLocalEndpoint = NWEndpoint.unix(path: Self.socketPath)
        guard let l = try? NWListener(using: params) else { print("Vertex 3D: nelze otevřít socket"); return }
        listener = l
        l.stateUpdateHandler = { st in if case .ready = st { chmod(APIServer.socketPath, 0o600) } }
        l.newConnectionHandler = { [weak self] c in c.start(queue: .global()); self?.read(c, Data()) }; l.start(queue: .global()) }
    /// protokol: jeden JSON na řádek → jedna JSON odpověď na řádek (stejné jako desktop verze)
    private func read(_ c: NWConnection, _ buf: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, done, err in
            var b = buf; if let data { b.append(data) }
            if let nl = b.firstIndex(of: 10) { self?.handle(c, Data(b[..<nl])); return }
            if done || err != nil || b.count > 16 << 20 { c.cancel() } else { self?.read(c, b) } } }
    private func handle(_ c: NWConnection, _ line: Data) {
        Task { @MainActor in
            let j = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any]
            let out = j.map { CommandExecutor.run($0) } ?? ["error": "neplatný JSON"]
            var data = (try? JSONSerialization.data(withJSONObject: out)) ?? Data("{}".utf8); data.append(10)
            c.send(content: data, completion: .contentProcessed { _ in c.cancel() }) } }
}
#endif
