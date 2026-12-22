import QtQuick

// Keep the stroke thickness independent of aspect ratio, especially on
// portrait game covers and landscape cards sharing a single row.
Item {
    id: frame
    property real weight: 5
    property bool gold: false
    property bool sunken: false
    Accessible.ignored: true
    Rectangle {
        anchors.fill: parent
        color: "transparent"
        border.color: frame.gold ? TsukiTheme.accent : TsukiTheme.outline
        border.width: frame.gold ? 2 : 1
    }
}
