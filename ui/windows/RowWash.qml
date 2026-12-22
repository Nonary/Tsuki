import QtQuick

Item {
    id: wash
    required property bool focused
    required property bool hovered
    Accessible.ignored: true
    Rectangle {
        visible: (wash.focused || wash.hovered)
        anchors.fill: parent
        color: wash.focused ? TsukiTheme.selection : TsukiTheme.hover
        Rectangle {
            visible: wash.focused
            width: 3; height: parent.height
            color: TsukiTheme.focus
        }
    }
    InkLine {
        anchors.bottom: parent.bottom
        width: parent.width
        gold: true
        height: wash.focused && !LauncherNavigation.pointer ? 4 : 2
    }
}
