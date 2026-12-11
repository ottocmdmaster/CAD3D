import Foundation
import simd
import SceneKit
import ModelIO
import SceneKit.ModelIO
#if os(macOS)
import AppKit
typealias PlatformFont = NSFont
#else
import UIKit
typealias PlatformFont = UIFont
#endif

typealias V3 = SIMD3<Double>
struct Poly { var v: [V3]; var n: V3; var w: Double
    init?(_ v: [V3]) { guard v.count >= 3 else { return nil }
        var nn = V3(0,0,0); for i in 0..<v.count { let a = v[i], b = v[(i+1)%v.count]
            nn += V3((a.y-b.y)*(a.z+b.z), (a.z-b.z)*(a.x+b.x), (a.x-b.x)*(a.y+b.y)) }
        let l = simd_length(nn); if l < 1e-12 { return nil }
        self.v = v; n = nn / l; w = simd_dot(n, v[0]) }
    func flipped() -> Poly { var p = self; p.v.reverse(); p.n = -n; p.w = -w; return p } }

final class BSP {
    var plane: (n: V3, w: Double)?; var front: BSP?; var back: BSP?; var polys: [Poly] = []
    static let eps = 1e-6
    init(_ p: [Poly] = []) { if !p.isEmpty { build(p) } }
    func invert() { polys = polys.map { $0.flipped() }; if let p = plane { plane = (-p.n, -p.w) }
        front?.invert(); back?.invert(); swap(&front, &back) }
    static func split(_ p: Poly, _ pl: (n: V3, w: Double), _ cf: inout [Poly], _ cb: inout [Poly], _ f: inout [Poly], _ b: inout [Poly]) {
        var types = [Int](); var t = 0
        for x in p.v { let d = simd_dot(pl.n, x) - pl.w; let ty = d < -eps ? 2 : (d > eps ? 1 : 0); t |= ty; types.append(ty) }
        switch t {
        case 0: if simd_dot(pl.n, p.n) > 0 { cf.append(p) } else { cb.append(p) }
        case 1: f.append(p)
        case 2: b.append(p)
        default:
            var fv = [V3](), bv = [V3]()
            for i in 0..<p.v.count { let j = (i+1) % p.v.count; let ti = types[i], tj = types[j], vi = p.v[i], vj = p.v[j]
                if ti != 2 { fv.append(vi) }; if ti != 1 { bv.append(vi) }
                if (ti | tj) == 3 { let tt = (pl.w - simd_dot(pl.n, vi)) / simd_dot(pl.n, vj - vi); let m = vi + (vj - vi) * tt; fv.append(m); bv.append(m) } }
            if let q = Poly(fv) { f.append(q) }; if let q = Poly(bv) { b.append(q) } } }
    func clip(_ ps: [Poly]) -> [Poly] { guard let pl = plane else { return ps }
        var f = [Poly](), b = [Poly](), cf = [Poly](), cb = [Poly]()
        for p in ps { BSP.split(p, pl, &cf, &cb, &f, &b) }
        f += cf; b += cb
        f = front != nil ? front!.clip(f) : f
        b = back != nil ? back!.clip(b) : []
        return f + b }
    func clipTo(_ o: BSP) { polys = o.clip(polys); front?.clipTo(o); back?.clipTo(o) }
    func all() -> [Poly] { polys + (front?.all() ?? []) + (back?.all() ?? []) }
    func build(_ ps: [Poly]) { if ps.isEmpty { return }
        if plane == nil { plane = (ps[0].n, ps[0].w) }
        var f = [Poly](), b = [Poly]()
        for p in ps { var cf = [Poly](), cb = [Poly](); BSP.split(p, plane!, &cf, &cb, &f, &b); polys += cf + cb }
        if !f.isEmpty { if front == nil { front = BSP() }; front!.build(f) }
        if !b.isEmpty { if back == nil { back = BSP() }; back!.build(b) } }
}

enum Geometry {
    static func polys(_ m: MeshData) -> [Poly] { stride(from: 0, to: m.indices.count - 2, by: 3).compactMap {
        Poly([m.vertices[m.indices[$0]], m.vertices[m.indices[$0+1]], m.vertices[m.indices[$0+2]]].map { V3($0.x, $0.y, $0.z) }) } }
    static func mesh(_ ps: [Poly]) -> MeshData { var m = MeshData(); var idx = [String: Int]()
        func id(_ p: V3) -> Int { let k = "\(Int((p.x*1e4).rounded())),\(Int((p.y*1e4).rounded())),\(Int((p.z*1e4).rounded()))"
            if let i = idx[k] { return i }; m.vertices.append(Vec3(p.x, p.y, p.z)); idx[k] = m.vertices.count-1; return m.vertices.count-1 }
        for p in ps { let i0 = id(p.v[0]); for i in 1..<(p.v.count-1) { let a = id(p.v[i]), b = id(p.v[i+1]); if a != i0 && b != i0 && a != b { m.indices += [i0, a, b] } } }
        return m }

    static func boolean(_ op: BooleanOp, _ a: MeshData, _ b: MeshData) -> MeshData {
        let A = BSP(polys(a)), B = BSP(polys(b))
        switch op {
        case .union: A.clipTo(B); B.clipTo(A); B.invert(); B.clipTo(A); B.invert(); A.build(B.all())
        case .subtract: A.invert(); A.clipTo(B); B.clipTo(A); B.invert(); B.clipTo(A); B.invert(); A.build(B.all()); A.invert()
        case .intersect: A.invert(); B.clipTo(A); B.invert(); A.clipTo(B); B.clipTo(A); A.build(B.all()); A.invert() }
        return mesh(A.all()) }

    // ---- primitiva ----
    static func local(_ s: Shape) -> [[V3]] {
        let n = max(3, s.sides ?? 40)
        func ring(_ r: Double, _ z: Double, _ k: Int) -> [V3] { (0..<k).map { let a = Double($0) / Double(k) * 2 * .pi; return V3(cos(a) * r, sin(a) * r, z) } }
        var f = [[V3]]()
        switch s.kind {
        case .box, .text:
            let p = { (x: Double, y: Double, z: Double) in V3(x, y, z) }
            let a = p(-0.5,-0.5,0), b = p(0.5,-0.5,0), c = p(0.5,0.5,0), d = p(-0.5,0.5,0), e = p(-0.5,-0.5,1), g = p(0.5,-0.5,1), h = p(0.5,0.5,1), i = p(-0.5,0.5,1)
            f = [[a,d,c,b],[e,g,h,i],[a,b,g,e],[b,c,h,g],[c,d,i,h],[d,a,e,i]]
        case .cylinder, .cone:
            let r = 0.5, top = s.kind == .cone ? 0.0 : r; let lo = ring(r, 0, n), hi = ring(top, 1, n)
            f.append(lo.reversed()); if top > 0 { f.append(hi) }
            for i in 0..<n { let j = (i+1) % n; f.append(top > 0 ? [lo[i], lo[j], hi[j], hi[i]] : [lo[i], lo[j], hi[i]]) }
        case .sphere:
            let rows = max(8, n/2); let cols = n
            func pt(_ r: Int, _ c: Int) -> V3 { let th = Double(r) / Double(rows) * .pi, ph = Double(c % cols) / Double(cols) * 2 * .pi
                return V3(0.5 * sin(th) * cos(ph), 0.5 * sin(th) * sin(ph), 0.5 - 0.5 * cos(th)) }
            for r in 0..<rows { for c in 0..<cols {
                if r == 0 { f.append([pt(0,0), pt(1,c+1), pt(1,c)]) }
                else if r == rows-1 { f.append([pt(r,c), pt(r,c+1), pt(rows,0)]) }
                else { f.append([pt(r,c), pt(r,c+1), pt(r+1,c+1), pt(r+1,c)]) } } }
        case .torus:
            let R = 0.38, rr = 0.12, nu = n, nv = max(8, n/3)  // vnitřní rozměr: v celku 1x1x(0.5)
            func pt(_ u: Int, _ v: Int) -> V3 { let a = Double(u % nu)/Double(nu)*2 * .pi, b = Double(v % nv)/Double(nv)*2 * .pi
                return V3((R + rr*cos(b))*cos(a), (R + rr*cos(b))*sin(a), 0.5 + rr*sin(b)*(0.5/0.12)*0.24) }
            for u in 0..<nu { for v in 0..<nv { f.append([pt(u,v), pt(u+1,v), pt(u+1,v+1), pt(u,v+1)]) } }
        case .pyramid:
            let a = V3(-0.5,-0.5,0), b = V3(0.5,-0.5,0), c = V3(0.5,0.5,0), d = V3(-0.5,0.5,0), t = V3(0,0,1)
            f = [[a,d,c,b],[a,b,t],[b,c,t],[c,d,t],[d,a,t]]
        case .wedge:
            let a = V3(-0.5,-0.5,0), b = V3(0.5,-0.5,0), c = V3(0.5,0.5,0), d = V3(-0.5,0.5,0), e = V3(-0.5,0.5,1), g = V3(0.5,0.5,1)
            f = [[a,d,c,b],[a,b,c,d].count == 0 ? [] : [b,c,g],[a,e,d],[a,b,g,e],[d,e,g,c]]
            f = [[a,d,c,b],[b,c,g],[a,e,d],[a,b,g,e],[d,e,g,c]] }
        return f }

    static func worldMesh(_ s: Shape) -> MeshData {
        if let m = s.mesh { return m }
        if s.kind == .text { return textMesh(s) }
        let sz = V3(s.size.x, s.size.y, s.size.z)
        let rx = simd_quatd(angle: s.rotation.x * .pi/180, axis: V3(1,0,0)), ry = simd_quatd(angle: s.rotation.y * .pi/180, axis: V3(0,1,0)), rz = simd_quatd(angle: s.rotation.z * .pi/180, axis: V3(0,0,1))
        let q = rz * ry * rx; let c = V3(0, 0, sz.z / 2)
        let pos = V3(s.position.x, s.position.y, s.position.z)
        let ps = local(s).compactMap { poly -> Poly? in Poly(poly.map { q.act($0 * sz - c) + c + pos }) }
        return mesh(ps) }
    static func mesh(for s: Shape) -> MeshData { worldMesh(s) }

    /// 3D text přes SceneKit SCNText: výška písmen = size.y, extruze = size.z, šířka se řídí délkou textu (size.x se ignoruje)
    static func textMesh(_ s: Shape) -> MeshData {
        let t = SCNText(string: (s.text?.isEmpty == false ? s.text! : "Text"), extrusionDepth: 1); t.flatness = 0.1; t.font = PlatformFont.boldSystemFont(ofSize: 10)
        _ = MDLMesh(scnGeometry: t)   // SceneKit naplní geometrii textu až po tomto
        let (lo, hi) = t.boundingBox; let h = max(0.001, Double(hi.y - lo.y)); let k = s.size.y / h
        var tris = [[V3]]()
        let q = simd_quatd(angle: s.rotation.z * .pi/180, axis: V3(0,0,1)) * simd_quatd(angle: s.rotation.y * .pi/180, axis: V3(0,1,0)) * simd_quatd(angle: s.rotation.x * .pi/180, axis: V3(1,0,0))
        let w = Double(hi.x - lo.x) * k, c = V3(w/2, s.size.y/2, s.size.z/2)
        let g: SCNGeometry = t
        let src = g.sources(for: .vertex)[0]; let data = src.data; let stride = src.dataStride; let off = src.dataOffset; let n = src.vectorCount
        var vs = [V3](); data.withUnsafeBytes { (r: UnsafeRawBufferPointer) in for i in 0..<n { let b = i * stride + off
            let x = r.loadUnaligned(fromByteOffset: b, as: Float.self), y = r.loadUnaligned(fromByteOffset: b + 4, as: Float.self), z = r.loadUnaligned(fromByteOffset: b + 8, as: Float.self)
            vs.append(V3((Double(x) - Double(lo.x)) * k, (Double(y) - Double(lo.y)) * k, Double(z) * s.size.z)) } }
        for el in g.elements where el.primitiveType == .triangles { let bpi = el.bytesPerIndex
            el.data.withUnsafeBytes { (r: UnsafeRawBufferPointer) in for f in 0..<el.primitiveCount { var tri = [V3]()
                for j in 0..<3 { let o = (f * 3 + j) * bpi; let idx = bpi == 2 ? Int(r.loadUnaligned(fromByteOffset: o, as: UInt16.self)) : Int(r.loadUnaligned(fromByteOffset: o, as: UInt32.self)); tri.append(vs[idx]) }
                tris.append(tri) } } }
        let pos = V3(s.position.x, s.position.y, s.position.z)
        return mesh(tris.compactMap { Poly($0.map { q.act($0 - c) + c + pos - V3(w/2, s.size.y/2, 0)  }) }) }

    /// Import STL (binární i ASCII); scale = násobič, vycentruje na (position.x,y) a položí na position.z
    static func importSTL(_ d: Data, scale: Double = 1, at p: Vec3 = Vec3()) -> MeshData? {
        var tris = [[V3]]()
        if d.count > 84, 84 + Int(d.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 80, as: UInt32.self) }) * 50 == d.count {
            let n = Int(d.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 80, as: UInt32.self) })
            d.withUnsafeBytes { r in for i in 0..<n { let b = 84 + i * 50 + 12; tris.append((0..<3).map { j in
                V3((0..<3).map { Double(r.loadUnaligned(fromByteOffset: b + j * 12 + $0 * 4, as: Float.self)) * scale }.withUnsafeBufferPointer { V3($0[0], $0[1], $0[2]) }) }) } }
        } else { var vs = [V3](); for l in String(decoding: d, as: UTF8.self).split(whereSeparator: \.isNewline) { let w = l.split(separator: " "); if w.first == "vertex", w.count == 4 { vs.append(V3(Double(w[1])! * scale, Double(w[2])! * scale, Double(w[3])! * scale)) } }
            for i in stride(from: 0, to: vs.count - 2, by: 3) { tris.append([vs[i], vs[i+1], vs[i+2]]) } }
        guard !tris.isEmpty else { return nil }
        var lo = V3(repeating: 1e18), hi = V3(repeating: -1e18); for t in tris { for v in t { lo = simd_min(lo, v); hi = simd_max(hi, v) } }
        let sh = V3(p.x - (lo.x + hi.x) / 2, p.y - (lo.y + hi.y) / 2, p.z - lo.z)
        return mesh(tris.compactMap { Poly($0.map { $0 + sh }) }) }

    /// sjednocení těles skupiny minus díry; nepřekrývající se části se jen slepí
    static func groupMesh(_ ss: [Shape]) -> MeshData {
        var acc: MeshData?
        for s in ss where !s.isHole { let m = worldMesh(s); if m.indices.isEmpty { continue }
            guard let a = acc else { acc = m; continue }
            if overlap(a, m) { acc = boolean(.union, a, m) } else { var r = a; let off = r.vertices.count; r.vertices += m.vertices; r.indices += m.indices.map { $0 + off }; acc = r } }
        guard var r = acc else { return MeshData() }
        for h in ss where h.isHole { let m = worldMesh(h); if overlap(r, m) { r = boolean(.subtract, r, m) } }
        return r }

    static func bbox(_ m: MeshData) -> (V3, V3) { var lo = V3(repeating: 1e18), hi = V3(repeating: -1e18)
        for v in m.vertices { let p = V3(v.x, v.y, v.z); lo = simd_min(lo, p); hi = simd_max(hi, p) }; return (lo, hi) }
    static func overlap(_ a: MeshData, _ b: MeshData) -> Bool { let x = bbox(a), y = bbox(b)
        return x.0.x <= y.1.x && x.1.x >= y.0.x && x.0.y <= y.1.y && x.1.y >= y.0.y && x.0.z <= y.1.z && x.1.z >= y.0.z }

    nonisolated(unsafe) static var cache: [String: (Shape, MeshData)] = [:]
    static func cached(_ s: Shape) -> MeshData { if let c = cache[s.id], c.0 == s { return c.1 }
        let m = worldMesh(s); cache[s.id] = (s, m); return m }

    nonisolated(unsafe) static var partsCache: [String: (Shape, [(String, MeshData)])] = [:]
    /// Barevné díly skupiny: každé těleso si drží svou barvu, pozdější těleso překrývá dřívější, díry se odečtou.
    static func parts(_ g: Shape) -> [(String, MeshData)] {
        if let c = partsCache[g.id], c.0 == g { return c.1 }
        let ch = g.children ?? []; let solids = ch.filter { !$0.isHole }, holes = ch.filter { $0.isHole }.map { worldMesh($0) }
        let ms = solids.map { worldMesh($0) }; var out = [(String, MeshData)]()
        for (i, sh) in solids.enumerated() { var m = ms[i]
            for h in holes where overlap(m, h) { m = boolean(.subtract, m, h) }
            for j in (i+1)..<max(i+1, ms.count) where overlap(m, ms[j]) { m = boolean(.subtract, m, ms[j]) }
            if !m.indices.isEmpty { out.append((sh.color, m)) } }
        if out.isEmpty { out = [(g.color, worldMesh(g))] }
        partsCache[g.id] = (g, out); return out }

    /// Každý nehole objekt zůstává samostatný (barva), jen se z něj odečtou překrývající se díry.
    static func evaluate(_ shapes: [Shape], showHoles: Bool) -> [RenderItem] {
        let holes = shapes.filter { $0.isHole }.map { (cached($0), $0) }
        var out = [RenderItem]()
        for s in shapes where !s.isHole {
            let pieces: [(String, MeshData)] = s.children != nil ? parts(s) : [(s.color, cached(s))]
            for (col, pm) in pieces { var m = pm
                for h in holes where overlap(m, h.0) { m = boolean(.subtract, m, h.0) }
                out.append(RenderItem(shapeID: s.id, color: col, mesh: m, isHole: false)) } }
        if showHoles { for h in holes { out.append(RenderItem(shapeID: h.1.id, color: "#999999", mesh: h.0, isHole: true)) } }
        return out }

    static func stl(_ items: [RenderItem]) -> Data {
        var d = Data(count: 80); let tris = items.filter { !$0.isHole }.flatMap { it in stride(from: 0, to: it.mesh.indices.count - 2, by: 3).map { (it.mesh, $0) } }
        var c = UInt32(tris.count); d.append(Data(bytes: &c, count: 4))
        for (m, i) in tris { let a = m.vertices[m.indices[i]], b = m.vertices[m.indices[i+1]], cc = m.vertices[m.indices[i+2]]
            let n = simd_normalize(simd_cross(V3(b.x-a.x,b.y-a.y,b.z-a.z), V3(cc.x-a.x,cc.y-a.y,cc.z-a.z)))
            var f: [Float] = [n.x,n.y,n.z,a.x,a.y,a.z,b.x,b.y,b.z,cc.x,cc.y,cc.z].map { Float($0.isNaN ? 0 : $0) }
            d.append(Data(bytes: &f, count: 48)); d.append(Data(count: 2)) }
        return d }
    static func obj(_ items: [RenderItem]) -> Data { var s = ""; var off = 1
        for it in items where !it.isHole { s += "o \(it.shapeID)\n"; for v in it.mesh.vertices { s += "v \(v.x) \(v.y) \(v.z)\n" }
            for i in stride(from: 0, to: it.mesh.indices.count - 2, by: 3) { s += "f \(it.mesh.indices[i]+off) \(it.mesh.indices[i+1]+off) \(it.mesh.indices[i+2]+off)\n" }
            off += it.mesh.vertices.count }
        return s.data(using: .utf8)! }
}
