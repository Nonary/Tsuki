import QtQuick

Washi {
    id: panel
    required property bool selected
    required property bool hovered
    required property bool pressed
    required property bool focused
    property bool action: false
    property int landscapeIndex: -1
    color: action ? "transparent" : selected ? TsukiTheme.selectedCard : pressed ? TsukiTheme.pressed : hovered ? TsukiTheme.cardHover : TsukiTheme.card
    radius: TsukiTheme.radius
    border.width: !action && (selected || landscapeIndex < 0) ? (focused ? 2 : 1) : 0
    border.color: focused && selected ? TsukiTheme.selectedCaption : focused ? TsukiTheme.focus : TsukiTheme.outline
    BrushStroke {
        anchors.fill: parent
        visible: panel.action
        focused: panel.focused
        strength: panel.pressed ? 0.72 : panel.hovered ? 0.9 : 1
    }
}
