import QtQuick

Washi {
    id: panel
    required property bool selected
    required property bool hovered
    required property bool pressed
    required property bool focused
    property bool action: false
    property int landscapeIndex: -1
    color: action ? "transparent" : pressed ? TsukiTheme.hover : selected ? TsukiTheme.selection : hovered ? TsukiTheme.raised : TsukiTheme.surface
    radius: TsukiTheme.radius
    border.width: !action && (selected || landscapeIndex < 0) ? (focused ? 2 : 1) : 0
    border.color: focused ? TsukiTheme.focus : selected ? TsukiTheme.line : TsukiTheme.outline
    BrushStroke {
        anchors.fill: parent
        visible: panel.action
        focused: panel.focused
        strength: panel.pressed ? 0.72 : panel.hovered ? 0.9 : 1
    }
    Rectangle {
        visible: panel.selected && !panel.action
        anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter
        width: parent.width - 24; height: 2; color: TsukiTheme.accent
    }
}
