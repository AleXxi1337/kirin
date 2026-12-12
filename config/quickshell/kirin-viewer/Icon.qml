import QtQuick

// A Material Symbols glyph by ligature name, as kirin draws them.
Text {
    property int size: 24
    property bool fill: false

    color: Look.onSurface
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
    font.family: "Material Symbols Rounded"
    font.pixelSize: size
    font.hintingPreference: Font.PreferNoHinting
    font.variableAxes: ({ FILL: fill ? 1 : 0, opsz: size, wght: 400 })
}
