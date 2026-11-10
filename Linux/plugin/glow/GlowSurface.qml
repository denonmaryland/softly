import QtQuick
import "Looks.js" as Looks

// One glow look drawn live inside this item, as if it were a window: the
// settings hero and every gallery tile. `time` and `level` come from the
// owner so a whole gallery breathes together; call advance(dt) each frame
// when particles are on.
Item {
    id: surface
    property var look: Looks.resolve({})
    property real time: 0
    property real level: 0.7
    property real radius: 10
    // Pattern cells and particles scale down with the tile, so a thumbnail
    // reads like the look on a real window seen from further away.
    property real cellScale: 1
    property bool particles: false
    property color base: "#0d121c"
    readonly property var glyphs: Looks.atlasGlyphs(look)

    function advance(dt) { if (particles && look.particles !== "off") parts.advance(dt) }

    Rectangle { anchors.fill: parent; radius: surface.radius; color: surface.base }

    GlyphAtlas { id: glyphAtlas; glyphs: surface.glyphs }

    ShaderEffect {
        anchors.fill: parent
        blending: true
        fragmentShader: Qt.resolvedUrl("glow.frag.qsb")
        property var atlas: glyphAtlas.source
        property vector2d uRes: Qt.vector2d(width, height)
        property real uTime: surface.time
        property real uLevel: surface.level
        property real uStrength: surface.look.strength
        property real uReach: surface.look.reach
        property real uTurb: surface.look.turb
        property real uScale: (50 + surface.look.scale * 330) * surface.cellScale
        property real uDrift: surface.look.drift
        property real uMilk: surface.look.milk
        property real uTexAmt: surface.look.texAmt
        property real uTexSize: surface.look.texSize
        property real uCell: Math.max(1, Looks.cellSize(surface.look) * surface.cellScale)
        property real uRadius: surface.radius
        property real uGlyphs: Math.max(1, surface.glyphs.length)
        property real uMotion: surface.look.motion
        property real uCover: 1
        property real uEdges: Looks.EDGES[surface.look.edges] || 0
        property real uTex: Looks.TEX[surface.look.tex] || 0
        property real uPal: Looks.PALETTES[surface.look.pal] || 0
        property real uShape: Looks.SHAPES[surface.look.shape] || 0
        property vector4d uR0: Qt.vector4d(0, 0, width, height)
        property vector4d uR1: Qt.vector4d(0, 0, 0, 0)
        property vector4d uR2: Qt.vector4d(0, 0, 0, 0)
        property vector4d uR3: Qt.vector4d(0, 0, 0, 0)
        property vector4d uR4: Qt.vector4d(0, 0, 0, 0)
        property vector4d uR5: Qt.vector4d(0, 0, 0, 0)
        property vector3d uActA: Qt.vector3d(1, 0, 0)
        property vector3d uActB: Qt.vector3d(0, 0, 0)
        property color uColA: surface.look.colA
        property color uColB: surface.look.colB
    }

    Particles {
        id: parts
        anchors.fill: parent
        visible: surface.particles && surface.look.particles !== "off"
        look: surface.look
        rects: [{ x: 0, y: 0, w: surface.width, h: surface.height }]
        targets: [0]
        glyphs: surface.glyphs
        time: surface.time
        level: surface.level
        emitting: true
        rounding: surface.radius
        sizeScale: surface.cellScale
        maxParticles: 400
    }
}
