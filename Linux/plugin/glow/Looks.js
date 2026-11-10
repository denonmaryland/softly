.pragma library
// Recording glow looks. The same table drives the Glow Lab page the looks were
// designed in; keep ids stable, softly.json stores them.
//
// A look is a full parameter set. softly.json may also carry overrides (a look
// pasted from the Glow Lab), which resolve() lays over the named look.

var BASE = {
    strength: 1.0, reach: 0.4, edges: "bottom", target: "focused",
    turb: 0.6, scale: 0.55, drift: 0.3,
    colA: "#ffffff", colB: "#6f9bff", milk: 0.2, pal: "two",
    tex: "smooth", texSize: 0.4, texAmt: 0.85, motion: 0.5,
    glyphs: "ramp", shape: "circle",
    particles: "off", pAmount: 0.5, pSpeed: 0.35, pColor: "#ffffff"
};

var CATEGORIES = [
    { id: "haze", name: "Haze & light" },
    { id: "texture", name: "Texture" },
    { id: "type", name: "Type & symbols" },
    { id: "asciifx", name: "ASCII FX" },
    { id: "pattern", name: "Patterns & shapes" },
    { id: "particles", name: "Particles" }
];

function L(cat, name, icon, o) {
    var p = {};
    for (var k in BASE) p[k] = BASE[k];
    for (var j in o) p[j] = o[j];
    p.cat = cat; p.name = name; p.icon = icon;
    return p;
}

var LOOKS = {
    // haze & light
    milk:      L("haze", "Milk", "", { strength: 0.95, reach: 0.30, turb: 0.55, scale: 0.55, drift: 0.30, colA: "#eef4ff", colB: "#6f9bff", milk: 0.65, texAmt: 0.6, pColor: "#cfe0ff" }),
    aurora:    L("haze", "Aurora", "", { strength: 1.05, reach: 0.34, edges: "all", turb: 0.85, scale: 0.65, drift: 0.22, colA: "#b8ffe2", colB: "#7a5cff", milk: 0.25, tex: "grain", texSize: 0.25, texAmt: 0.45, pColor: "#b8ffe2" }),
    ember:     L("haze", "Ember", "", { strength: 1.10, reach: 0.42, turb: 0.95, scale: 0.45, drift: 0.60, colA: "#ffd9a8", colB: "#ff4d2e", milk: 0.15, tex: "grain", texSize: 0.35, texAmt: 0.55, particles: "spark", pAmount: 0.45, pSpeed: 0.22, pColor: "#ffb347" }),
    caustics:  L("haze", "Caustics", "≈", { reach: 0.62, turb: 0.5, scale: 0.7, colA: "#e6fdff", colB: "#0aa6c9", milk: 0.25, tex: "caustics", texAmt: 0.9 }),
    inferno:   L("haze", "Inferno", "", { strength: 1.15, reach: 0.5, turb: 1.1, scale: 0.45, drift: 0.9, colA: "#ffe66b", colB: "#ff3a00", milk: 0.1, pal: "ramp", particles: "embers", pAmount: 0.55, pSpeed: 0.5, pColor: "#ffb04a" }),
    oilslick:  L("haze", "Oil slick", "", { reach: 0.42, edges: "all", turb: 1.0, scale: 0.8, drift: 0.2, colA: "#ffffff", colB: "#5b3cff", milk: 0.05, pal: "iri" }),
    storm:     L("haze", "Storm", "ϟ", { reach: 0.55, edges: "all", turb: 0.9, scale: 0.5, colA: "#f3eeff", colB: "#6b4dff", tex: "electric", texAmt: 0.95, motion: 0.6 }),
    // texture
    riso:      L("texture", "Riso", "", { strength: 1.15, reach: 0.48, edges: "sides", turb: 0.80, colA: "#fff3f8", colB: "#ff4f9a", milk: 0.10, tex: "dither", texSize: 0.35, texAmt: 0.85, pColor: "#ffc2dc" }),
    newsprint: L("texture", "Halftone", "●", { strength: 1.10, reach: 0.50, turb: 0.75, colA: "#ffffff", colB: "#46c2ff", tex: "halftone", texSize: 0.45, texAmt: 0.85 }),
    film:      L("texture", "Film", "", { reach: 0.45, colA: "#fff1df", colB: "#c99456", milk: 0.35, tex: "grain", texSize: 0.15, texAmt: 1.0 }),
    mosaic:    L("texture", "Mosaic", "▦", { reach: 0.5, turb: 0.8, colA: "#ffe3f1", colB: "#7c5cff", tex: "mosaic", texSize: 0.45 }),
    etching:   L("texture", "Etching", "▨", { reach: 0.6, turb: 0.7, colA: "#fff6e3", colB: "#c79a5b", milk: 0.1, tex: "hatch", texSize: 0.3 }),
    amber:     L("texture", "Amber CRT", "▤", { reach: 0.5, colA: "#ffd27a", colB: "#ff7a00", milk: 0.1, tex: "crt", texSize: 0.3, texAmt: 0.95 }),
    glitch:    L("texture", "Glitch", "▚", { strength: 1.1, reach: 0.45, colA: "#ffffff", colB: "#ff2e88", tex: "glitch", texSize: 0.4, texAmt: 1.0, motion: 0.6 }),
    // type & symbols
    phosphor:  L("type", "Phosphor", "@", { strength: 1.20, reach: 0.55, turb: 0.70, scale: 0.50, colA: "#d4ffbf", colB: "#1fd46b", milk: 0.0, tex: "ascii", texSize: 0.40, texAmt: 0.90 }),
    rain:      L("type", "Glyph rain", "ｱ", { reach: 0.75, colA: "#e2ffe2", colB: "#00e05a", milk: 0.0, tex: "rain", glyphs: "kana", texSize: 0.3, texAmt: 1.0, motion: 0.45 }),
    braille:   L("type", "Braille", "⣿", { reach: 0.55, colA: "#ffffff", colB: "#8fa7ff", milk: 0.05, tex: "ascii", glyphs: "braille", texSize: 0.25, texAmt: 0.95 }),
    teletext:  L("type", "Teletext", "▓", { reach: 0.55, colA: "#ffe2b8", colB: "#ff7a00", milk: 0.0, tex: "ascii", glyphs: "blocks", texSize: 0.45, texAmt: 1.0 }),
    binary:    L("type", "Binary", "01", { reach: 0.6, colA: "#d2f7ff", colB: "#00b4ff", milk: 0.0, tex: "symbols", glyphs: "binary", texSize: 0.3, texAmt: 0.95, motion: 0.5 }),
    circuit:   L("type", "Circuit", "┼", { reach: 0.6, colA: "#c9fff3", colB: "#00cf9e", milk: 0.0, tex: "symbols", glyphs: "box", texSize: 0.35, texAmt: 0.95, motion: 0.2 }),
    melody:    L("type", "Melody", "♫", { reach: 0.5, colA: "#f3e8ff", colB: "#a35cff", milk: 0.1, tex: "symbols", glyphs: "music", texSize: 0.5, texAmt: 0.9, motion: 0.3, particles: "symbols", pAmount: 0.35, pSpeed: 0.35, pColor: "#e3c8ff" }),
    // patterns & shapes
    honeycomb: L("pattern", "Honeycomb", "⬡", { reach: 0.55, colA: "#fff4c4", colB: "#ffb000", milk: 0.05, tex: "hex", texSize: 0.45 }),
    crystal:   L("pattern", "Crystal", "◇", { reach: 0.55, colA: "#eafcff", colB: "#69c3ff", milk: 0.1, tex: "crystal", texSize: 0.55, motion: 0.3 }),
    shards:    L("pattern", "Shards", "△", { reach: 0.5, colA: "#ffffff", colB: "#ff5ec4", milk: 0.0, pal: "iri", tex: "tri", texSize: 0.5 }),
    topo:      L("pattern", "Topographic", "〰", { reach: 0.7, colA: "#eaffdf", colB: "#58c26a", milk: 0.0, tex: "contour", texSize: 0.5, motion: 0.3 }),
    blueprint: L("pattern", "Blueprint", "#", { reach: 0.6, colA: "#e8f2ff", colB: "#2f7dff", milk: 0.05, tex: "grid", texSize: 0.35 }),
    truchet:   L("pattern", "Maze", "◠", { reach: 0.55, colA: "#f2eaff", colB: "#8b5cf6", milk: 0.0, tex: "truchet", texSize: 0.45 }),
    led:       L("pattern", "LED board", "⁘", { reach: 0.55, colA: "#ffe8e0", colB: "#ff3b30", milk: 0.0, tex: "led", texSize: 0.3, texAmt: 1.0 }),
    equalizer: L("pattern", "Equalizer", "▁▃▆", { reach: 0.6, colA: "#eafff8", colB: "#10d6a0", milk: 0.0, pal: "rainbow", tex: "eq", texSize: 0.35, texAmt: 0.95, motion: 0.6 }),
    sonar:     L("pattern", "Sonar", "◎", { reach: 0.8, colA: "#e6f7ff", colB: "#2fa8ff", milk: 0.05, tex: "sonar", texSize: 0.4, motion: 0.5 }),
    silk:      L("pattern", "Silk", "∿", { reach: 0.7, colA: "#fff0f7", colB: "#d36ba6", milk: 0.15, tex: "silk", texSize: 0.3, motion: 0.4 }),
    hazard:    L("pattern", "Hazard", "⧄", { reach: 0.35, colA: "#fff6b8", colB: "#ffc400", milk: 0.0, tex: "stripes", texSize: 0.55, motion: 0.4 }),
    constellation: L("pattern", "Starlight", "★", { reach: 0.6, colA: "#fff8d9", colB: "#ffc83d", milk: 0.05, tex: "shapes", shape: "star", texSize: 0.5 }),
    valentine: L("pattern", "Valentine", "♥", { reach: 0.55, colA: "#ffe3ec", colB: "#ff3d7f", milk: 0.1, tex: "shapes", shape: "heart", texSize: 0.55, glyphs: "hearts", particles: "symbols", pAmount: 0.3, pSpeed: 0.3, pColor: "#ff8fb1" }),
    // particles
    gold:      L("particles", "Gold dust", "✦", { strength: 0.70, reach: 0.24, turb: 0.50, scale: 0.60, drift: 0.25, colA: "#fff1c9", colB: "#c8891e", milk: 0.30, particles: "dust", pAmount: 0.75, pSpeed: 0.30, pColor: "#ffd27a" }),
    sparkler:  L("particles", "Sparkler", "✺", { strength: 0.55, reach: 0.18, scale: 0.40, drift: 0.40, colA: "#fff6e0", colB: "#ff9d3b", milk: 0.35, particles: "spark", pAmount: 0.80, pSpeed: 0.12, pColor: "#ffe2a0" }),
    fizz:      L("particles", "Fizz", "○", { strength: 0.6, reach: 0.25, colA: "#e8fbff", colB: "#4fc3ff", milk: 0.3, particles: "bubbles", pAmount: 0.6, pSpeed: 0.45, pColor: "#bff0ff" }),
    snowfall:  L("particles", "Snowfall", "❄", { strength: 0.6, reach: 0.3, colA: "#ffffff", colB: "#9cc2ff", milk: 0.5, particles: "snow", pAmount: 0.7, pSpeed: 0.35, pColor: "#ffffff" }),
    fireflies: L("particles", "Fireflies", "·", { strength: 0.5, reach: 0.35, colA: "#f4ffb8", colB: "#3e7d2a", milk: 0.1, particles: "fireflies", pAmount: 0.55, pSpeed: 0.4, pColor: "#e8ff6a" }),
    confetti:  L("particles", "Confetti", "▰", { strength: 0.55, reach: 0.25, colA: "#ffffff", colB: "#ff5ec4", milk: 0.2, pal: "rainbow", particles: "confetti", pAmount: 0.55, pSpeed: 0.5 }),
    bokeh:     L("particles", "Bokeh", "◍", { strength: 0.7, reach: 0.35, colA: "#ffe3f2", colB: "#8a5cff", milk: 0.3, particles: "bokeh", pAmount: 0.5, pSpeed: 0.3, pColor: "#ffb3d9" }),
    // ASCII FX: techniques adapted from ascii-diorama (MIT, see THIRD_PARTY_NOTICES.md)
    edgeink: L("asciifx", "Edge ink", "/", {strength: 1.15, reach: 0.6, turb: 0.9, scale: 0.5, colA: "#f2f7ff", colB: "#7aa2ff", milk: 0.0, tex: "edge", texAmt: 1.0, glyphs: "fx"}),
    fine70: L("asciifx", "Fine ramp", "&", {strength: 1.2, reach: 0.62, turb: 0.75, scale: 0.5, colA: "#fff4e6", colB: "#ff8a5c", milk: 0.0, tex: "ramp70", texSize: 0.3, texAmt: 1.0, glyphs: "r70"}),
    diorama: L("asciifx", "Diorama", "^", {strength: 1.2, reach: 0.7, turb: 0.8, scale: 0.5, colA: "#fff1d6", colB: "#5aa874", milk: 0.0, tex: "relief", texSize: 0.45, texAmt: 1.0, motion: 0.4, glyphs: "fx"}),
    meadow: L("asciifx", "Meadow", "|", {strength: 1.15, reach: 0.58, turb: 0.7, colA: "#fff3b0", colB: "#58c25a", milk: 0.0, tex: "meadow", texAmt: 1.0, glyphs: "fx"}),
    tide: L("asciifx", "Tide", "~", {strength: 1.15, reach: 0.62, colA: "#f4ffff", colB: "#16a6c9", milk: 0.0, tex: "tide", texAmt: 1.0, motion: 0.45, glyphs: "fx"}),
    voicebloom: L("asciifx", "Voice bloom", "O", {strength: 1.2, reach: 0.55, turb: 0.7, colB: "#b07cff", milk: 0.0, tex: "bloom", texSize: 0.45, texAmt: 1.0}),
    transcript: L("asciifx", "Transcript", "a_", {strength: 1.15, reach: 0.8, colB: "#8fb3ff", milk: 0.0, tex: "typing", texSize: 0.25, texAmt: 1.0, glyphs: "typing"}),
    ansi: L("asciifx", "ANSI 16", "▒", {strength: 1.2, reach: 0.6, turb: 0.8, colA: "#fff27a", colB: "#ff3fd0", milk: 0.0, tex: "ansi", texSize: 0.35, texAmt: 1.0, glyphs: "fx"}),
    terminal: L("asciifx", "Terminal", ">_", {strength: 1.2, reach: 0.6, turb: 0.7, scale: 0.5, colA: "#e8ffd9", colB: "#2ee66b", milk: 0.0, tex: "term", texSize: 0.35, texAmt: 1.0}),
    isolines: L("asciifx", "Isolines", "╭", {strength: 1.15, reach: 0.75, turb: 0.8, colA: "#eafcff", colB: "#3fb6ff", milk: 0.0, tex: "iso", texSize: 0.5, texAmt: 1.0, motion: 0.4, glyphs: "fx"})
};

// Looks in display order, grouped by category.
var ORDER = (function () {
    var out = [];
    for (var c = 0; c < CATEGORIES.length; c++)
        for (var id in LOOKS) if (LOOKS[id].cat === CATEGORIES[c].id) out.push(id);
    return out;
})();

var GLYPHSETS = {
    ramp: " .:-=+*#%@", blocks: " ░▒▓█", braille: " ⠂⠆⠖⠶⡶⣶⣾⣿", binary: "01",
    kana: "ｱｲｳｴｵｶｷｸｹｺｻｼｽｾｿﾀﾁﾂﾃﾄﾅﾆﾇﾈﾉ012345789", hexd: "0123456789ABCDEF",
    box: "─│┌┐└┘├┤┬┴┼╭╮╯╰", music: "♪♫♩♬", stars: "✦✧★☆✶·+", hearts: "♥♡",
    arrows: "↑↗→↘↓↙←↖", math: "+×÷=≠∞∑π√∆",
    // owned by the ASCII FX modes, which index into them directly
    fx: " .:-=+*#%@/\\|─_~^',;oO&$░▒▓█v`",
    r70: " .'`^\",:;Il!i><~+_-?][}{1)(|\\/tfjrxnuvczXYUJCLQ0OZmwqpdbkhao*#MW&8%B@$",
    typing: "softly is listening. say it and it writes itself. "
};
// ASCII FX modes that need their own atlas, whatever Characters says.
var FXGLYPH = { edge: "fx", ramp70: "r70", relief: "fx", meadow: "fx", tide: "fx", typing: "typing", ansi: "fx", iso: "fx" };

// Shader mode numbers; glow.frag switches on these.
var TEX = { smooth: 0, grain: 1, dither: 2, halftone: 3, ascii: 4, symbols: 5, rain: 6, hex: 7, tri: 8, crystal: 9, crt: 10, contour: 11, hatch: 12, mosaic: 13, truchet: 14, led: 15, stripes: 16, eq: 17, sonar: 18, shapes: 19, electric: 20, caustics: 21, silk: 22, glitch: 23, grid: 24,
    edge: 25, ramp70: 26, relief: 27, meadow: 28, tide: 29, bloom: 30, typing: 31, ansi: 32, term: 33, iso: 34 };
var EDGES = { bottom: 0, sides: 1, all: 2 };
var PALETTES = { two: 0, ramp: 1, rainbow: 2, iri: 3 };
var SHAPES = { circle: 0, diamond: 1, star: 2, heart: 3, plus: 4, triangle: 5, ring: 6 };
var PARTICLES = ["off", "spark", "dust", "embers", "bubbles", "snow", "fireflies", "confetti", "bokeh", "symbols"];
// Pattern cell size in logical px, from the Size knob (0..1).
var CELL = { grain: [1, 4], dither: [1, 6], halftone: [4, 16], ascii: [7, 21], symbols: [9, 24], rain: [9, 22], hex: [10, 40], tri: [12, 48], crystal: [10, 40], crt: [2, 6], hatch: [4, 12], mosaic: [5, 22], truchet: [10, 36], led: [6, 18], stripes: [8, 36], eq: [6, 18], sonar: [6, 24], shapes: [10, 34], silk: [5, 18], glitch: [3, 10], grid: [8, 24],
    edge: [8, 22], ramp70: [5, 14], relief: [8, 20], meadow: [8, 20], tide: [8, 20], bloom: [8, 22], typing: [9, 20], ansi: [6, 16], term: [9, 22], iso: [8, 24] };

function cellSize(p) {
    var r = CELL[p.tex] || [6, 20];
    return r[0] + (r[1] - r[0]) * p.texSize;
}

function glyphList(id) {
    return Array.from(GLYPHSETS[id] || GLYPHSETS.ramp);
}

// The atlas a look draws with: its mode's own set, else its Characters choice.
function atlasGlyphs(p) {
    return glyphList(FXGLYPH[p.tex] || p.glyphs);
}

// The settings for the glow: the named look, then any valid overrides.
function resolve(config) {
    config = config || {};
    var base = LOOKS[config.look] || LOOKS.milk;
    var p = {};
    for (var k in BASE) p[k] = base[k];
    var o = config.overrides || {};
    for (var key in BASE) {
        if (!(key in o)) continue;
        var v = o[key], d = BASE[key];
        if (typeof d === "number" && typeof v === "number" && isFinite(v)) p[key] = Math.max(0, Math.min(2, v));
        else if (typeof d === "string" && typeof v === "string" && v.length <= 32) p[key] = v;
    }
    p.name = (config.overrides && Object.keys(config.overrides).length) ? "Custom" : base.name;
    return p;
}
