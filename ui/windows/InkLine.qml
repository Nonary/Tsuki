import QtQuick

Item {
    id: line
    property bool seam: false
    property bool gold: false
    height: seam ? 10 : 4
    Accessible.ignored: true
    Rectangle {
        anchors.centerIn: parent
        width: parent.width
        height: 1
        color: TsukiTheme.outline
    }
}
