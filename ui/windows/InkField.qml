import QtQuick

Item {
    id: field
    property bool focused: false
    property bool hovered: false
    property bool invalid: false
    implicitHeight: 38
    Rectangle {
        anchors.fill: parent
        radius: TsukiTheme.radius
        color: TsukiTheme.field
        border.width: field.focused || field.invalid ? 2 : 1
        border.color: field.invalid ? TsukiTheme.error : field.focused ? TsukiTheme.focus :
                      field.hovered ? TsukiTheme.muted : TsukiTheme.line
    }
}
