import QtQuick
import QtQuick.Controls.Basic as Basic
import "assets/material/MaterialIcons.js" as MaterialIcons

// Decorative glyph. Give the containing action/status a visible text label.
Item {
    id: root
    property string name: "extension"
    property color color: palette.text
    property int size: 24  // logical pixels; Qt rasterizes SVG for the actual DPR
    readonly property string resolvedName: MaterialIcons.resolve(name)
    readonly property url source: Qt.resolvedUrl("assets/material/" + resolvedName + ".svg")

    implicitWidth: size
    implicitHeight: size
    Accessible.ignored: true

    // Use the public Controls icon renderer, not text ligatures, icon themes,
    // private QML types or GPU effects. Basic has no native minimum insets.
    Basic.ToolButton {
        anchors.fill: parent
        enabled: false  // decorative: never intercept the containing row's input
        focusPolicy: Qt.NoFocus
        Accessible.ignored: true
        padding: 0
        background: null
        display: Basic.AbstractButton.IconOnly
        icon.source: root.source
        icon.color: root.color
        icon.width: Math.min(root.width, root.height)
        icon.height: Math.min(root.width, root.height)
    }
}
