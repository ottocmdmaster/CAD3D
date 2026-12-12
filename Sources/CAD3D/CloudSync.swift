import Foundation

/// Přenos modelů přes iCloud Drive. Výchozí místo ukládání zůstává ~/Documents/cad3D (Mac) / Documents/cad3D (iPhone, iPad);
/// iCloud jen kopíruje soubory (.stl, .cad3D) mezi tou složkou a složkou cad3D v kontejneru iCloud Drive (novější přepíše starší, mazání se nepřenáší).
enum CloudSync {
    static let containerID = "iCloud.cz.otto.cad3d"
    static let enabledKey = "icloudSync"
    static var enabled: Bool { get { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true } set { UserDefaults.standard.set(newValue, forKey: enabledKey) } }
    static let exts: Set<String> = ["stl", "cad3d"]

    /// složka v iCloudu (nil = iCloud Drive není k dispozici / nepřihlášen)
    nonisolated static func cloudDir() -> URL? {
        let fm = FileManager.default
#if os(macOS)
        let base = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Mobile Documents/" + containerID.replacingOccurrences(of: ".", with: "~") + "/Documents")
        guard fm.fileExists(atPath: base.path) else { return nil }
#else
        guard let base = fm.url(forUbiquityContainerIdentifier: containerID)?.appendingPathComponent("Documents") else { return nil }
#endif
        let d = base.appendingPathComponent("cad3D"); try? fm.createDirectory(at: d, withIntermediateDirectories: true); return d }

    private nonisolated static func listing(_ dir: URL) -> [String: URL] {
        let fm = FileManager.default; var out: [String: URL] = [:]
        for u in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] {
            var n = u.lastPathComponent
            if n.hasPrefix(".") && n.hasSuffix(".icloud") { n = String(n.dropFirst().dropLast(7)); try? fm.startDownloadingUbiquitousItem(at: dir.appendingPathComponent(n)); continue }  // soubor ještě není stažený
            if exts.contains((n as NSString).pathExtension.lowercased()) { out[n] = u } }
        return out }
    private nonisolated static func mtime(_ u: URL) -> Date { (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }

    /// obousměrná synchronizace; vrací počet zkopírovaných souborů nebo nil, pokud iCloud není dostupný
    @discardableResult nonisolated static func sync(local: URL) -> Int? {
        guard let cloud = cloudDir() else { return nil }
        let fm = FileManager.default; try? fm.createDirectory(at: local, withIntermediateDirectories: true)
        let a = listing(local), b = listing(cloud); var n = 0
        func copy(_ from: URL, _ to: URL) { try? fm.removeItem(at: to); if (try? fm.copyItem(at: from, to: to)) != nil { n += 1 } }
        for name in Set(a.keys).union(b.keys) {
            switch (a[name], b[name]) {
            case (let l?, nil): copy(l, cloud.appendingPathComponent(name))
            case (nil, let c?): copy(c, local.appendingPathComponent(name))
            case (let l?, let c?): let ml = mtime(l), mc = mtime(c)
                if ml > mc.addingTimeInterval(2) { copy(l, c) } else if mc > ml.addingTimeInterval(2) { copy(c, l) }
            default: break } }
        return n }
}
