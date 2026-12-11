import Foundation
import SwiftUI

/// Jazyk rozhraní (kód ISO): cs, en + překlady ve Strings.swift. Výchozí podle systému, jinak angličtina.
/// Views mají @AppStorage("lang"), takže se po přepnutí překreslí.
enum Lang {
    static var supported: [String] { Strings.names.map(\.code) }
    static var defaultCode: String { let c = String(Locale.preferredLanguages.first?.prefix(2) ?? "en"); return supported.contains(c) ? c : "en" }
    static var code: String { let c = UserDefaults.standard.string(forKey: "lang") ?? defaultCode; return supported.contains(c) ? c : "en" }
    static var isEN: Bool { code == "en" }
    static var englishName: String { Strings.names.first { $0.code == code }?.english ?? "English" }
}
/// T(česky, anglicky): cs/en přímo, ostatní jazyky hledá v tabulce podle anglického textu (jinak angličtina).
func T(_ cs: String, _ en: String) -> String {
    switch Lang.code { case "cs": return cs; case "en": return en; default: return Strings.table[Lang.code]?[en] ?? en } }

#if os(macOS)
import AppKit
extension Lang {
    /// při úplně prvním spuštění se appka zeptá na jazyk (výchozí = jazyk systému)
    @MainActor static func firstRunPrompt() {
        guard UserDefaults.standard.string(forKey: "lang") == nil else { return }
        let a = NSAlert(); a.messageText = "Language / Jazyk / Sprache / Langue …"; a.informativeText = "You can change it later in the Language menu."
        let pop = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 240, height: 26))
        for l in Strings.names { pop.addItem(withTitle: l.native) }
        if let i = Strings.names.firstIndex(where: { $0.code == defaultCode }) { pop.selectItem(at: i) }
        a.accessoryView = pop; a.addButton(withTitle: "OK"); a.runModal()
        UserDefaults.standard.set(Strings.names[max(0, pop.indexOfSelectedItem)].code, forKey: "lang") }
}

#endif

struct LanguagePicker: View {
    @AppStorage("lang") var lang = Lang.defaultCode
    var body: some View { Picker(selection: $lang) { ForEach(Strings.names, id: \.code) { Text($0.native).tag($0.code) } } label: { Label("Language", systemImage: "globe") }.pickerStyle(.menu) }
}
