import AppKit

/// The particle layer of a glow look (sparks, dust, embers, bubbles, snow,
/// fireflies, confetti, bokeh, floating symbols): Linux/plugin/glow/Particles.qml
/// line for line, drawn with Core Graphics. Rectangles are in this view's
/// points, y down, like the QML canvas.
final class GlowParticlesView: NSView {
    struct Particle {
        var ri: Int, kind: String, gen: Int
        var life = 0.0, max = 1.0, seed: Double, rot: Double, vr: Double, size = 1.0
        var x = 0.0, y = 0.0, vx = 0.0, vy = 0.0
        var color: NSColor?
        var alt = false
        var ch = "·"
    }

    var look: GlowLook?
    var rects: [CGRect] = []
    var time = 0.0
    var level = 0.0
    var emitting = false
    var rounding = 12.0
    var sizeScale = 1.0
    var maxParticles = 2000
    private var list: [Particle] = []
    private var dt = 0.0

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    var count: Int { list.count }
    func reset() { list = []; needsDisplay = true }
    func advance(_ d: Double) { dt = d; needsDisplay = true }

    private static let rates: [String: Double] = ["spark": 260, "dust": 120, "embers": 90, "bubbles": 30, "snow": 40,
                                                  "fireflies": 10, "confetti": 70, "bokeh": 8, "symbols": 16]

    private func rnd(_ a: Double, _ b: Double) -> Double { a + Double.random(in: 0..<1) * (b - a) }

    private func color(_ hex: String, _ a: Double) -> CGColor {
        let c = hex.glowRGB
        return CGColor(srgbRed: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: CGFloat(max(0, min(1, a))))
    }

    private func edgePoint(_ r: CGRect, _ edges: String) -> (x: Double, y: Double, nx: Double, ny: Double) {
        let choices: [Character] = edges == "bottom" ? ["b"] : edges == "sides" ? ["b", "b", "l", "r"] : ["b", "t", "l", "r"]
        let e = choices.randomElement()!
        let rx = Double(r.minX), ry = Double(r.minY), rw = Double(r.width), rh = Double(r.height)
        switch e {
        case "b": return (rx + .random(in: 0..<1) * rw, ry + rh - 1, 0, -1)
        case "t": return (rx + .random(in: 0..<1) * rw, ry + 1, 0, 1)
        case "l": return (rx + 1, ry + .random(in: 0..<1) * rh, 1, 0)
        default: return (rx + rw - 1, ry + .random(in: 0..<1) * rh, -1, 0)
        }
    }

    private func spawn(_ r: CGRect, _ ri: Int, _ kind: String, _ gen: Int, from: Particle?) {
        guard let L = look else { return }
        let k = sizeScale
        var P = Particle(ri: ri, kind: kind, gen: gen, seed: rnd(0, 100), rot: rnd(0, 6.28), vr: rnd(-3, 3))
        if let from {
            let a0 = atan2(from.vy, from.vx) + rnd(-0.8, 0.8), sp0 = hypot(from.vx, from.vy) * 0.75
            P.x = from.x; P.y = from.y; P.vx = cos(a0) * sp0; P.vy = sin(a0) * sp0; P.max = from.max * 0.55
            list.append(P)
            return
        }
        let e = edgePoint(r, L.edgesName), dir = atan2(e.ny, e.nx)
        let reachPx = (L.edgesName == "bottom" ? Double(r.height) : Double(min(r.width, r.height)) * 0.5) * (0.12 + 0.8 * L.reach)
        var a = 0.0, sp = 0.0
        P.x = e.x; P.y = e.y
        switch kind {
        case "spark": a = dir + rnd(-0.6, 0.6); sp = rnd(120, 380) * k; P.max = rnd(0.45, 1.35)
        case "dust": a = dir + rnd(-0.7, 0.7); sp = rnd(10, 38) * k; P.max = rnd(3, 7); P.size = rnd(0.5, 2.4) * k
        case "embers": a = dir + rnd(-0.5, 0.5); sp = rnd(40, 110) * k; P.max = rnd(1.2, 2.6); P.size = rnd(0.6, 1.6) * k
        case "bubbles": a = dir + rnd(-0.3, 0.3); sp = rnd(18, 50) * k; P.max = rnd(2.5, 5); P.size = rnd(2.5, 8) * k
        case "snow":
            a = .pi / 2 + rnd(-0.3, 0.3); sp = rnd(14, 34) * k
            P.x = Double(r.minX) + .random(in: 0..<1) * Double(r.width); P.y = Double(r.minY) + 2
            P.max = rnd(6, 12); P.size = rnd(0.6, 2.2) * k
        case "fireflies":
            a = rnd(0, 6.28); sp = rnd(4, 14) * k
            P.x = e.x + e.nx * rnd(0, reachPx); P.y = e.y + e.ny * rnd(0, reachPx); P.max = rnd(4, 8); P.size = rnd(1, 2.2) * k
        case "confetti":
            a = dir + rnd(-0.55, 0.55); sp = rnd(180, 360) * k; P.max = rnd(2, 3.6); P.size = rnd(3, 6) * k
            if L.palName == "rainbow" || L.palName == "iri" {
                P.color = NSColor(hue: .random(in: 0..<1), saturation: 0.9, brightness: 0.82, alpha: 1)
            } else {
                let pick = [L.colA, L.colB, L.pColor, "#ffffff"].randomElement()!
                P.color = NSColor(cgColor: color(pick, 1))
            }
        case "bokeh":
            a = dir + rnd(-0.6, 0.6); sp = rnd(4, 14) * k
            P.x = e.x + e.nx * rnd(0, reachPx); P.y = e.y + e.ny * rnd(0, reachPx)
            P.max = rnd(3, 6); P.size = rnd(10, 32) * k; P.alt = Double.random(in: 0..<1) < 0.4
        case "symbols":
            a = dir + rnd(-0.4, 0.4); sp = rnd(18, 45) * k; P.max = rnd(2.5, 4.5); P.size = rnd(10, 20) * k
            P.ch = L.glyphs.filter { $0 != " " }.randomElement() ?? "·"
        default: return
        }
        P.vx = cos(a) * sp; P.vy = sin(a) * sp
        list.append(P)
    }

    /// A soft radial sprite: "glow" (white core into the colour) or "disc" (bokeh).
    private func dot(_ ctx: CGContext, _ hex: String, _ kind: String, _ x: Double, _ y: Double, _ s: Double, _ a: Double) {
        guard a > 0.003, s > 0 else { return }
        let stops: [(CGFloat, CGColor)] = kind == "disc"
            ? [(0, color(hex, 0.55)), (0.72, color(hex, 0.42)), (0.86, color(hex, 0.5)), (1, color(hex, 0))]
            : [(0, CGColor(gray: 1, alpha: 1)), (0.18, color(hex, 0.9)), (0.45, color(hex, 0.22)), (1, color(hex, 0))]
        guard let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                 colors: stops.map(\.1) as CFArray, locations: stops.map(\.0)) else { return }
        ctx.saveGState()
        ctx.setAlpha(CGFloat(min(1, a)))
        let c = CGPoint(x: x, y: y)
        ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: CGFloat(s), options: [])
        ctx.restoreGState()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        guard let L = look, L.particles != "off" else { list = []; return }
        let kind = L.particles, t = time, lvl = level, d = dt, k = sizeScale
        dt = 0
        list.removeAll { $0.kind != kind }
        let slow = kind == "spark" ? 0.06 + L.pSpeed * 0.94 : 0.25 + L.pSpeed * 1.5
        let sdt = d * slow
        let targets = Array(rects.indices)
        if emitting {
            for i in targets {
                let r = rects[i]
                let w = Double(r.width), h = Double(r.height)
                let edgeLen = kind == "snow" || L.edgesName == "bottom" ? w : L.edgesName == "sides" ? w + 2 * h : 2 * (w + h)
                var rate = L.pAmount * max(0, lvl - 0.05) * (Self.rates[kind] ?? 0) * (edgeLen / 900) / max(0.35, k)
                if kind == "spark" { rate *= slow * 1.5 + 0.2 }
                var n = rate * d
                while n > 0 {
                    if Double.random(in: 0..<1) < n, list.count < maxParticles { spawn(r, i, kind, 0, from: nil) }
                    n -= 1
                }
            }
        }
        let pc = L.pColor
        for i in targets {
            let r = rects[i]
            ctx.saveGState()
            let corner = min(rounding, Double(r.width) / 2, Double(r.height) / 2)
            ctx.addPath(CGPath(roundedRect: r, cornerWidth: corner, cornerHeight: corner, transform: nil))
            ctx.clip()
            ctx.setBlendMode(kind == "confetti" ? .normal : .plusLighter)
            for p in list where p.ri == i {
                let f = p.life / p.max, fade = max(0, f < 0.1 ? f / 0.1 : 1 - (f - 0.1) / 0.9)
                switch kind {
                case "spark":
                    ctx.setStrokeColor(color(pc, fade * 0.95)); ctx.setLineWidth((p.gen == 0 ? 1.6 : 1.1) * max(0.6, k))
                    ctx.move(to: CGPoint(x: p.x - p.vx * 0.045, y: p.y - p.vy * 0.045)); ctx.addLine(to: CGPoint(x: p.x, y: p.y)); ctx.strokePath()
                    dot(ctx, pc, "glow", p.x, p.y, 4 * k, fade)
                case "dust":
                    let tw = 0.45 + 0.55 * abs(sin(t * (1.5 + p.seed.truncatingRemainder(dividingBy: 3)) + p.seed))
                    dot(ctx, pc, "glow", p.x, p.y, p.size * 4.2 * (0.7 + 0.5 * tw), fade * tw)
                case "embers":
                    let fl = 0.6 + 0.4 * sin(t * 20 + p.seed * 9)
                    ctx.setStrokeColor(color(pc, fade * 0.6 * fl)); ctx.setLineWidth(p.size)
                    ctx.move(to: CGPoint(x: p.x - p.vx * 0.05, y: p.y - p.vy * 0.05)); ctx.addLine(to: CGPoint(x: p.x, y: p.y)); ctx.strokePath()
                    dot(ctx, pc, "glow", p.x, p.y, p.size * 4, fade * fl)
                case "bubbles":
                    let s = p.size * (f > 0.92 ? 1 + (f - 0.92) * 6 : 1)
                    ctx.setStrokeColor(color(pc, fade * 0.7)); ctx.setLineWidth(1)
                    ctx.strokeEllipse(in: CGRect(x: p.x - s, y: p.y - s, width: 2 * s, height: 2 * s))
                    let hs = max(0.6, s * 0.18)
                    ctx.setFillColor(CGColor(gray: 1, alpha: fade * 0.6))
                    ctx.fillEllipse(in: CGRect(x: p.x - s * 0.35 - hs, y: p.y - s * 0.35 - hs, width: 2 * hs, height: 2 * hs))
                case "snow": dot(ctx, pc, "glow", p.x, p.y, p.size * 3, fade * 0.9)
                case "fireflies":
                    let pu = pow(0.5 + 0.5 * sin(t * 1.7 + p.seed * 2), 3)
                    dot(ctx, pc, "glow", p.x, p.y, p.size * 6, fade * (0.15 + 0.85 * pu))
                case "confetti":
                    ctx.saveGState()
                    ctx.translateBy(x: p.x, y: p.y); ctx.rotate(by: p.rot); ctx.scaleBy(x: cos(p.rot * 2.3), y: 1)
                    ctx.setAlpha(fade); ctx.setFillColor((p.color ?? .white).cgColor)
                    ctx.fill(CGRect(x: -p.size / 2, y: -p.size, width: p.size, height: p.size * 2))
                    ctx.restoreGState()
                case "bokeh": dot(ctx, p.alt ? L.colB : pc, "disc", p.x, p.y, p.size, fade * 0.45)
                case "symbols":
                    dot(ctx, pc, "glow", p.x, p.y, p.size, fade * 0.35)
                    ctx.saveGState()
                    ctx.translateBy(x: p.x, y: p.y); ctx.rotate(by: sin(p.rot) * 0.4)
                    ctx.setAlpha(fade)
                    let font = NSFont(name: "JetBrainsMono-SemiBold", size: max(6, p.size.rounded()))
                        ?? .monospacedSystemFont(ofSize: max(6, p.size.rounded()), weight: .semibold)
                    let text = NSAttributedString(string: p.ch, attributes: [.font: font, .foregroundColor: NSColor(cgColor: color(pc, 1)) ?? .white])
                    let size = text.size()
                    NSGraphicsContext.saveGraphicsState()
                    text.draw(at: NSPoint(x: -size.width / 2, y: -size.height / 2))
                    NSGraphicsContext.restoreGraphicsState()
                    ctx.restoreGState()
                default: break
                }
            }
            ctx.restoreGState()
        }
        var born: [Particle] = []
        for idx in list.indices.reversed() {
            var p = list[idx]
            p.life += sdt
            switch p.kind {
            case "spark":
                p.vy += 70 * k * sdt; let dr = pow(0.35, sdt); p.vx *= dr; p.vy *= dr
                if p.gen < 2, Double.random(in: 0..<1) < 2.2 * sdt { born.append(p) }
            case "dust":
                p.vx += sin(t * 1.1 + p.seed) * 10 * k * sdt; p.vy += (L.edgesName == "bottom" ? -5 * k : 0) * sdt
                let dr = pow(0.7, sdt); p.vx *= dr; p.vy *= dr
            case "embers":
                p.vx += sin(t * 3 + p.seed) * 40 * k * sdt; p.vy -= 20 * k * sdt
                let dr = pow(0.6, sdt); p.vx *= dr; p.vy *= dr
            case "bubbles": p.vx = sin(t * 2 + p.seed) * 12 * k; p.vy -= 6 * k * sdt
            case "snow": p.vx += sin(t * 0.8 + p.seed) * 6 * k * sdt
            case "fireflies":
                p.vx += sin(t * 0.7 + p.seed * 3) * 22 * k * sdt; p.vy += cos(t * 0.9 + p.seed) * 22 * k * sdt
                let dr = pow(0.5, sdt); p.vx *= dr; p.vy *= dr
            case "confetti":
                p.vy += 260 * k * sdt; let dr = pow(0.12, sdt); p.vx *= dr; p.vy *= dr; p.rot += p.vr * sdt * 3
            case "symbols": p.rot += p.vr * 0.2 * sdt
            default: break
            }
            p.x += p.vx * sdt; p.y += p.vy * sdt
            if p.life < p.max { list[idx] = p } else { list.remove(at: idx) }
        }
        for p in born where p.ri < rects.count { spawn(rects[p.ri], p.ri, p.kind, p.gen + 1, from: p) }
    }
}
