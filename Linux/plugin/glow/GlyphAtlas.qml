import QtQuick

// The characters a type look draws, one 40×64 cell each, white on clear,
// as a texture for glow.frag (`source`). Must live in the same window as the
// ShaderEffect that samples it.
Item {
    id: atlas
    property var glyphs: [" "]
    readonly property alias source: src
    width: 0; height: 0

    Row {
        id: row
        Repeater {
            model: atlas.glyphs
            Text {
                required property string modelData
                width: 40; height: 64
                text: modelData
                color: "white"
                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                font.family: "JetBrains Mono"; font.pixelSize: 44; font.weight: Font.Bold
            }
        }
    }
    ShaderEffectSource {
        id: src
        sourceItem: row
        hideSource: true
        live: true
        width: 1; height: 1; opacity: 0
    }
}
