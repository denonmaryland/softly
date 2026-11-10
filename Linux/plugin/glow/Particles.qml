import QtQuick
import "Looks.js" as Looks

// The particle layer of a glow look (sparks, dust, embers, bubbles, snow,
// fireflies, confetti, bokeh, floating symbols). Rectangles are in this item's
// coordinates, y down. Call advance(dt) once per frame while it is shown.
Canvas {
    id: particles
    property var look: Looks.resolve({})
    property var rects: []          // [{x, y, w, h}]
    property var targets: [0]       // indices into rects that get particles
    property var glyphs: Looks.glyphList("ramp")
    property real time: 0
    property real level: 0          // 0..1 voice level
    property bool emitting: false   // spawn new particles (existing ones finish either way)
    property real rounding: 10
    property real sizeScale: 1      // smaller for thumbnails
    property int maxParticles: 2000

    renderTarget: Canvas.FramebufferObject
    renderStrategy: Canvas.Cooperative
    visible: look.particles !== "off"
    property var ps: ({ list: [], cache: {} })
    property int count: 0
    property real dt: 0

    function reset() { ps.list = []; count = 0; requestPaint() }
    function advance(d) { dt = d; requestPaint() }
    onAvailableChanged: ps.cache = {}

    function hexRGB(h) { const n = parseInt(String(h).slice(1), 16); return [(n >> 16) & 255, (n >> 8) & 255, n & 255] }
    function rgba(hex, a) { const c = hexRGB(hex); return "rgba(" + c[0] + "," + c[1] + "," + c[2] + "," + a + ")" }
    function rnd(a, b) { return a + Math.random() * (b - a) }
    function sprite(ctx, hex, kind) {
        const key = kind + hex
        if (ps.cache[key]) return ps.cache[key]
        const g = ctx.createRadialGradient(0, 0, 0, 0, 0, 1)
        if (kind === "disc") {
            g.addColorStop(0, rgba(hex, 0.55)); g.addColorStop(0.72, rgba(hex, 0.42)); g.addColorStop(0.86, rgba(hex, 0.5)); g.addColorStop(1, rgba(hex, 0))
        } else {
            g.addColorStop(0, "rgba(255,255,255,1)"); g.addColorStop(0.18, rgba(hex, 0.9)); g.addColorStop(0.45, rgba(hex, 0.22)); g.addColorStop(1, rgba(hex, 0))
        }
        ps.cache[key] = g
        return g
    }
    function dot(ctx, g, x, y, s, a) {
        if (a <= 0.003 || s <= 0) return
        ctx.save(); ctx.translate(x, y); ctx.scale(s, s)
        ctx.globalAlpha = Math.min(1, a); ctx.fillStyle = g
        ctx.beginPath(); ctx.arc(0, 0, 1, 0, 6.2832); ctx.fill()
        ctx.restore()
    }
    function edgePoint(r) {
        const edges = look.edges === "bottom" ? ["b"] : look.edges === "sides" ? ["b", "b", "l", "r"] : ["b", "t", "l", "r"]
        const e = edges[Math.floor(Math.random() * edges.length)]
        if (e === "b") return { x: r.x + Math.random() * r.w, y: r.y + r.h - 1, nx: 0, ny: -1 }
        if (e === "t") return { x: r.x + Math.random() * r.w, y: r.y + 1, nx: 0, ny: 1 }
        if (e === "l") return { x: r.x + 1, y: r.y + Math.random() * r.h, nx: 1, ny: 0 }
        return { x: r.x + r.w - 1, y: r.y + Math.random() * r.h, nx: -1, ny: 0 }
    }
    function spawn(r, ri, kind, gen, from) {
        const L = look, k = sizeScale
        const P = { ri: ri, kind: kind, gen: gen, life: 0, seed: Math.random() * 100, rot: rnd(0, 6.28), vr: rnd(-3, 3), size: 1 }
        if (from) {
            const a0 = Math.atan2(from.vy, from.vx) + rnd(-0.8, 0.8), sp0 = Math.hypot(from.vx, from.vy) * 0.75
            P.x = from.x; P.y = from.y; P.vx = Math.cos(a0) * sp0; P.vy = Math.sin(a0) * sp0; P.max = from.max * 0.55
            ps.list.push(P); return
        }
        const e = edgePoint(r), dir = Math.atan2(e.ny, e.nx)
        const reachPx = (L.edges === "bottom" ? r.h : Math.min(r.w, r.h) * 0.5) * (0.12 + 0.8 * L.reach)
        let a, sp
        P.x = e.x; P.y = e.y
        switch (kind) {
        case "spark": a = dir + rnd(-0.6, 0.6); sp = rnd(120, 380) * k; P.max = rnd(0.45, 1.35); break
        case "dust": a = dir + rnd(-0.7, 0.7); sp = rnd(10, 38) * k; P.max = rnd(3, 7); P.size = rnd(0.5, 2.4) * k; break
        case "embers": a = dir + rnd(-0.5, 0.5); sp = rnd(40, 110) * k; P.max = rnd(1.2, 2.6); P.size = rnd(0.6, 1.6) * k; break
        case "bubbles": a = dir + rnd(-0.3, 0.3); sp = rnd(18, 50) * k; P.max = rnd(2.5, 5); P.size = rnd(2.5, 8) * k; break
        case "snow": a = Math.PI / 2 + rnd(-0.3, 0.3); sp = rnd(14, 34) * k; P.x = r.x + Math.random() * r.w; P.y = r.y + 2; P.max = rnd(6, 12); P.size = rnd(0.6, 2.2) * k; break
        case "fireflies": a = rnd(0, 6.28); sp = rnd(4, 14) * k; P.x = e.x + e.nx * rnd(0, reachPx); P.y = e.y + e.ny * rnd(0, reachPx); P.max = rnd(4, 8); P.size = rnd(1, 2.2) * k; break
        case "confetti": a = dir + rnd(-0.55, 0.55); sp = rnd(180, 360) * k; P.max = rnd(2, 3.6); P.size = rnd(3, 6) * k
            P.color = (L.pal === "rainbow" || L.pal === "iri") ? Qt.hsla(Math.random(), 0.9, 0.65, 1).toString() : [L.colA, L.colB, L.pColor, "#ffffff"][Math.floor(Math.random() * 4)]; break
        case "bokeh": a = dir + rnd(-0.6, 0.6); sp = rnd(4, 14) * k; P.x = e.x + e.nx * rnd(0, reachPx); P.y = e.y + e.ny * rnd(0, reachPx); P.max = rnd(3, 6); P.size = rnd(10, 32) * k; P.alt = Math.random() < 0.4; break
        case "symbols": {
            a = dir + rnd(-0.4, 0.4); sp = rnd(18, 45) * k; P.max = rnd(2.5, 4.5); P.size = rnd(10, 20) * k
            const gl = glyphs.filter(c => c !== " ")
            P.ch = gl.length ? gl[Math.floor(Math.random() * gl.length)] : "·"; break
        }
        default: return
        }
        P.vx = Math.cos(a) * sp; P.vy = Math.sin(a) * sp
        ps.list.push(P)
    }
    readonly property var rates: ({ spark: 260, dust: 120, embers: 90, bubbles: 30, snow: 40, fireflies: 10, confetti: 70, bokeh: 8, symbols: 16 })

    onPaint: {
        const ctx = getContext("2d")
        ctx.reset()
        ctx.clearRect(0, 0, width, height)
        const L = look, kind = L.particles, t = time, lvl = level, d = dt, k = sizeScale
        dt = 0
        if (kind === "off") { ps.list = []; count = 0; return }
        ps.list = ps.list.filter(p => p.kind === kind)
        const slow = kind === "spark" ? 0.06 + L.pSpeed * 0.94 : 0.25 + L.pSpeed * 1.5
        const sdt = d * slow
        const tg = targets.filter(i => rects[i])
        if (emitting) {
            for (const i of tg) {
                const r = rects[i]
                const edgeLen = kind === "snow" || L.edges === "bottom" ? r.w : L.edges === "sides" ? r.w + 2 * r.h : 2 * (r.w + r.h)
                let rate = L.pAmount * Math.max(0, lvl - 0.05) * rates[kind] * (edgeLen / 900) / Math.max(0.35, k)
                if (kind === "spark") rate *= slow * 1.5 + 0.2
                let n = rate * d
                while (n > 0) { if (Math.random() < n && ps.list.length < maxParticles) spawn(r, i, kind, 0, null); n -= 1 }
            }
        }
        const pc = L.pColor
        const glowG = sprite(ctx, pc, "glow")
        for (const i of tg) {
            const r = rects[i]
            ctx.save()
            ctx.beginPath(); ctx.roundedRect(r.x, r.y, r.w, r.h, rounding, rounding); ctx.clip()
            ctx.globalCompositeOperation = kind === "confetti" ? "source-over" : "lighter"
            for (const p of ps.list) {
                if (p.ri !== i) continue
                const f = p.life / p.max, fade = Math.max(0, f < 0.1 ? f / 0.1 : 1 - (f - 0.1) / 0.9)
                switch (kind) {
                case "spark":
                    ctx.globalAlpha = 1
                    ctx.strokeStyle = rgba(pc, fade * 0.95); ctx.lineWidth = (p.gen === 0 ? 1.6 : 1.1) * Math.max(0.6, k)
                    ctx.beginPath(); ctx.moveTo(p.x - p.vx * 0.045, p.y - p.vy * 0.045); ctx.lineTo(p.x, p.y); ctx.stroke()
                    dot(ctx, glowG, p.x, p.y, 4 * k, fade); break
                case "dust": {
                    const tw = 0.45 + 0.55 * Math.abs(Math.sin(t * (1.5 + p.seed % 3) + p.seed))
                    dot(ctx, glowG, p.x, p.y, p.size * 4.2 * (0.7 + 0.5 * tw), fade * tw); break }
                case "embers": {
                    const fl = 0.6 + 0.4 * Math.sin(t * 20 + p.seed * 9)
                    ctx.globalAlpha = 1
                    ctx.strokeStyle = rgba(pc, fade * 0.6 * fl); ctx.lineWidth = p.size
                    ctx.beginPath(); ctx.moveTo(p.x - p.vx * 0.05, p.y - p.vy * 0.05); ctx.lineTo(p.x, p.y); ctx.stroke()
                    dot(ctx, glowG, p.x, p.y, p.size * 4, fade * fl); break }
                case "bubbles": {
                    const s = p.size * (f > 0.92 ? 1 + (f - 0.92) * 6 : 1)
                    ctx.globalAlpha = 1
                    ctx.strokeStyle = rgba(pc, fade * 0.7); ctx.lineWidth = 1
                    ctx.beginPath(); ctx.arc(p.x, p.y, s, 0, 6.2832); ctx.stroke()
                    ctx.fillStyle = "rgba(255,255,255," + (fade * 0.6) + ")"
                    ctx.beginPath(); ctx.arc(p.x - s * 0.35, p.y - s * 0.35, Math.max(0.6, s * 0.18), 0, 6.2832); ctx.fill(); break }
                case "snow": dot(ctx, glowG, p.x, p.y, p.size * 3, fade * 0.9); break
                case "fireflies": {
                    const pu = Math.pow(0.5 + 0.5 * Math.sin(t * 1.7 + p.seed * 2), 3)
                    dot(ctx, glowG, p.x, p.y, p.size * 6, fade * (0.15 + 0.85 * pu)); break }
                case "confetti":
                    ctx.save(); ctx.translate(p.x, p.y); ctx.rotate(p.rot); ctx.scale(Math.cos(p.rot * 2.3), 1)
                    ctx.globalAlpha = fade; ctx.fillStyle = p.color; ctx.fillRect(-p.size / 2, -p.size, p.size, p.size * 2)
                    ctx.restore(); break
                case "bokeh": dot(ctx, sprite(ctx, p.alt ? L.colB : pc, "disc"), p.x, p.y, p.size, fade * 0.45); break
                case "symbols":
                    dot(ctx, glowG, p.x, p.y, p.size, fade * 0.35)
                    ctx.save(); ctx.translate(p.x, p.y); ctx.rotate(Math.sin(p.rot) * 0.4)
                    ctx.globalAlpha = fade; ctx.fillStyle = rgba(pc, 1)
                    ctx.font = "600 " + Math.max(6, Math.round(p.size)) + "px \"JetBrains Mono\""
                    ctx.textAlign = "center"; ctx.textBaseline = "middle"; ctx.fillText(p.ch, 0, 0)
                    ctx.restore(); break
                }
            }
            ctx.restore()
        }
        const born = []
        ps.list = ps.list.filter(p => {
            p.life += sdt
            switch (p.kind) {
            case "spark": { p.vy += 70 * k * sdt; const dr = Math.pow(0.35, sdt); p.vx *= dr; p.vy *= dr; if (p.gen < 2 && Math.random() < 2.2 * sdt) born.push(p); break }
            case "dust": { p.vx += Math.sin(t * 1.1 + p.seed) * 10 * k * sdt; p.vy += (L.edges === "bottom" ? -5 * k : 0) * sdt; const dr = Math.pow(0.7, sdt); p.vx *= dr; p.vy *= dr; break }
            case "embers": { p.vx += Math.sin(t * 3 + p.seed) * 40 * k * sdt; p.vy -= 20 * k * sdt; const dr = Math.pow(0.6, sdt); p.vx *= dr; p.vy *= dr; break }
            case "bubbles": p.vx = Math.sin(t * 2 + p.seed) * 12 * k; p.vy -= 6 * k * sdt; break
            case "snow": p.vx += Math.sin(t * 0.8 + p.seed) * 6 * k * sdt; break
            case "fireflies": { p.vx += Math.sin(t * 0.7 + p.seed * 3) * 22 * k * sdt; p.vy += Math.cos(t * 0.9 + p.seed) * 22 * k * sdt; const dr = Math.pow(0.5, sdt); p.vx *= dr; p.vy *= dr; break }
            case "confetti": { p.vy += 260 * k * sdt; const dr = Math.pow(0.12, sdt); p.vx *= dr; p.vy *= dr; p.rot += p.vr * sdt * 3; break }
            case "symbols": p.rot += p.vr * 0.2 * sdt; break
            }
            p.x += p.vx * sdt; p.y += p.vy * sdt
            return p.life < p.max
        })
        for (const p of born) spawn(rects[p.ri], p.ri, p.kind, p.gen + 1, p)
        count = ps.list.length
    }
}
