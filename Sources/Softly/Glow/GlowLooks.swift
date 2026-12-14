import Foundation
import JavaScriptCore

/// One glow look, resolved to the numbers glow.metal takes.
struct GlowLook: Equatable {
    var id: String
    var name: String
    var strength, reach, turb, scale, drift, milk, texAmt, texSize, motion: Double
    var cell: Double
    var edges, tex, pal, shape: Double
    var colA, colB, pColor: String
    var particles: String
    var palName: String
    var edgesName: String
    var pAmount, pSpeed: Double
    var glyphs: [String]
}

/// A category of looks, in the picker's order.
struct GlowCategory: Identifiable, Hashable {
    let id: String
    let name: String
}

/// A look as the picker lists it.
struct GlowLookEntry: Identifiable, Hashable {
    let id: String
    let name: String
    let icon: String
    let category: String
}

/// The glow looks, read from Omarchy's own table (Linux/plugin/glow/Looks.js,
/// copied into the app by scripts/build-app.sh) so both platforms have the
/// same 51 looks under the same ids.
@MainActor
final class GlowLooks {
    static let shared = GlowLooks()

    private let context: JSContext?
    private(set) var entries: [GlowLookEntry] = []
    private(set) var categories: [GlowCategory] = []
    private var cache: [String: GlowLook] = [:]

    private init() {
        guard let url = Bundle.main.url(forResource: "Looks", withExtension: "js"),
              var source = try? String(contentsOf: url, encoding: .utf8),
              let context = JSContext() else {
            self.context = nil
            return
        }
        // QML's library marker is not JavaScript.
        source = source.replacingOccurrences(of: ".pragma library", with: "")
        context.evaluateScript(source)
        context.evaluateScript("""
            function softlyCatalog() {
              return JSON.stringify({
                categories: CATEGORIES,
                looks: ORDER.map(function (id) { var l = LOOKS[id]; return { id: id, name: l.name, icon: l.icon, cat: l.cat }; })
              });
            }
            function softlyLook(config) {
              var p = resolve(JSON.parse(config));
              return JSON.stringify({ p: p, glyphs: atlasGlyphs(p), cell: cellSize(p),
                edges: EDGES[p.edges] || 0, tex: TEX[p.tex] || 0, pal: PALETTES[p.pal] || 0, shape: SHAPES[p.shape] || 0 });
            }
            function softlyDefaults(id) { var l = LOOKS[id]; return l ? JSON.stringify({ strength: l.strength, reach: l.reach }) : "null"; }
            """)
        self.context = context
        if let json = context.objectForKeyedSubscript("softlyCatalog")?.call(withArguments: [])?.toString(),
           let data = json.data(using: .utf8),
           let catalog = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            categories = (catalog["categories"] as? [[String: String]] ?? []).compactMap {
                guard let id = $0["id"], let name = $0["name"] else { return nil }
                return GlowCategory(id: id, name: name)
            }
            entries = (catalog["looks"] as? [[String: String]] ?? []).compactMap {
                guard let id = $0["id"], let name = $0["name"] else { return nil }
                return GlowLookEntry(id: id, name: name, icon: $0["icon"] ?? "", category: $0["cat"] ?? "")
            }
        }
    }

    var ids: [String] { entries.map(\.id) }

    /// The look's own strength and reach, for scaling a shuffled look to the user's taste.
    func defaults(_ id: String) -> (strength: Double, reach: Double)? {
        guard let json = context?.objectForKeyedSubscript("softlyDefaults")?.call(withArguments: [id])?.toString(),
              let data = json.data(using: .utf8),
              let d = try? JSONSerialization.jsonObject(with: data) as? [String: Double],
              let s = d["strength"], let r = d["reach"] else { return nil }
        return (s, r)
    }

    /// The named look with any overrides (strength, reach) laid over it.
    func look(_ id: String, overrides: [String: Double] = [:]) -> GlowLook? {
        let key = id + overrides.sorted { $0.key < $1.key }.map { "|\($0.key)=\($0.value)" }.joined()
        if let hit = cache[key] { return hit }
        let config: [String: Any] = ["look": id, "overrides": overrides]
        guard let context,
              let configJSON = try? JSONSerialization.data(withJSONObject: config),
              let json = context.objectForKeyedSubscript("softlyLook")?
                .call(withArguments: [String(decoding: configJSON, as: UTF8.self)])?.toString(),
              let data = json.data(using: .utf8),
              let out = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let p = out["p"] as? [String: Any] else { return nil }
        func n(_ k: String) -> Double { (p[k] as? NSNumber)?.doubleValue ?? 0 }
        func s(_ k: String) -> String { p[k] as? String ?? "" }
        func o(_ k: String) -> Double { (out[k] as? NSNumber)?.doubleValue ?? 0 }
        let look = GlowLook(
            id: id, name: s("name"),
            strength: n("strength"), reach: n("reach"), turb: n("turb"), scale: n("scale"), drift: n("drift"),
            milk: n("milk"), texAmt: n("texAmt"), texSize: n("texSize"), motion: n("motion"),
            cell: o("cell"), edges: o("edges"), tex: o("tex"), pal: o("pal"), shape: o("shape"),
            colA: s("colA"), colB: s("colB"), pColor: s("pColor"), particles: s("particles"),
            palName: s("pal"), edgesName: s("edges"),
            pAmount: n("pAmount"), pSpeed: n("pSpeed"),
            glyphs: out["glyphs"] as? [String] ?? [" "])
        cache[key] = look
        return look
    }
}

extension String {
    /// "#rrggbb" as 0...1 components, given to the shader as they are (like Qt does).
    var glowRGB: SIMD3<Float> {
        let hex = trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard hex.count == 6, let n = UInt32(hex, radix: 16) else { return SIMD3(1, 1, 1) }
        return SIMD3(Float((n >> 16) & 255) / 255, Float((n >> 8) & 255) / 255, Float(n & 255) / 255)
    }
}
