import SwiftUI
#if os(macOS)
import AppKit
typealias PlatformColor = NSColor
#else
import UIKit
typealias PlatformColor = UIColor
#endif

extension Color { var hexString: String { var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    PlatformColor(self).getRed(&r, green: &g, blue: &b, alpha: &a); return String(format: "#%02X%02X%02X", Int(r*255), Int(g*255), Int(b*255)) } }

extension Document {
    func update_each(_ ids: Set<String>, _ f: (inout Shape) -> Void) { checkpoint(); for i in shapes.indices where ids.contains(shapes[i].id) { f(&shapes[i]) } }
    func duplicate() { checkpoint(); var new = Set<String>(); for s in shapes where selection.contains(s.id) { var c = s; c.id = String(UUID().uuidString.prefix(6)).lowercased(); c.position.x += 10; c.position.y += 10; shapes.append(c); new.insert(c.id) }; selection = new }
}

struct Inspector: View { @ObservedObject var doc: Document; @AppStorage("lang") var lang = Lang.defaultCode
    var body: some View { ScrollView { VStack(alignment: .leading, spacing: 8) {
        Text(T("Vlastnosti", "Properties")).font(.headline)
        if let id = doc.selection.first, let s = doc.shape(id) {
            TextField(T("Název", "Name"), text: bind(id, \.name))
            if s.kind == .text { TextField("Text", text: Binding(get: { doc.shape(id)?.text ?? "" }, set: { v in doc.update(id) { $0.text = v } })) }
            Group { Text(T("Pozice (mm)", "Position (mm)")).font(.caption); xyz(id, \.position) }
            Group { Text(T("Rozměry (mm)", "Size (mm)")).font(.caption); xyz(id, \.size) }
            Group { Text(T("Rotace (°)", "Rotation (°)")).font(.caption); xyz(id, \.rotation) }
            ColorPicker(T("Barva", "Color"), selection: Binding(get: { Color(hex: s.color) }, set: { c in doc.update(id) { $0.setColor(c.hexString) } }))
            Toggle(T("Díra", "Hole"), isOn: Binding(get: { s.isHole }, set: { v in doc.update(id) { $0.isHole = v } }))
            Divider()
            Text(T("Boolean (vybrané tvary)", "Boolean (selected shapes)")).font(.caption)
            HStack { ForEach([("∪", BooleanOp.union), ("−", .subtract), ("∩", .intersect)], id: \.0) { t in Button(t.0) { merge(t.1) }.disabled(doc.selection.count < 2) } }
        } else { Text(T("Nic nevybráno", "Nothing selected")).foregroundStyle(.secondary) }
        Divider(); Toggle(T("Zobrazit díry", "Show holes"), isOn: $doc.showHoles)
        Text(T("Objektů: ", "Objects: ") + "\(doc.shapes.count)").font(.caption).foregroundStyle(.secondary)
    }.padding(10) } }
    func bind(_ id: String, _ kp: WritableKeyPath<Shape, String>) -> Binding<String> { Binding(get: { doc.shape(id)?[keyPath: kp] ?? "" }, set: { v in doc.update(id) { $0[keyPath: kp] = v } }) }
    func xyz(_ id: String, _ kp: WritableKeyPath<Shape, Vec3>) -> some View {
        HStack { ForEach([(\Vec3.x, "X"), (\Vec3.y, "Y"), (\Vec3.z, "Z")], id: \.1) { a in
            TextField(a.1, value: Binding(get: { doc.shape(id)?[keyPath: kp][keyPath: a.0] ?? 0 }, set: { v in doc.update(id) { $0[keyPath: kp][keyPath: a.0] = v } }), format: .number.precision(.fractionLength(0...2))).textFieldStyle(.roundedBorder) } } }
    func merge(_ op: BooleanOp) { let ss = doc.shapes.filter { doc.selection.contains($0.id) }; guard ss.count >= 2 else { return }
        var m = Geometry.mesh(for: ss[0]); for s in ss.dropFirst() { m = Geometry.boolean(op, m, Geometry.mesh(for: s)) }
        var r = ss[0]; r.mesh = m; r.name = "\(op.rawValue)"; r.isHole = false
        doc.checkpoint(); doc.shapes.removeAll { doc.selection.contains($0.id) }; doc.shapes.append(r); doc.selection = [r.id] }
}
