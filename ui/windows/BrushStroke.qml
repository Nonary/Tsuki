import QtQuick

Item {
    id: brush
    property bool gold: true
    property bool focused: false
    property real strength: 1
    Accessible.ignored: true
    Rectangle {
        anchors.fill: parent
        color: brush.gold ? TsukiTheme.accent : TsukiTheme.raised
        radius: TsukiTheme.radius
        opacity: brush.strength
        ConsoleFocus {
            focused: brush.focused
            border.color: brush.gold ? TsukiTheme.accentText : TsukiTheme.focus
            radius: TsukiTheme.radius
        }
    }
}
