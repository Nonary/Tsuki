import QtQuick

Rectangle {
    anchors.bottom: parent.bottom
    anchors.horizontalCenter: parent.horizontalCenter
    width: parent.width - 4 * height
    radius: height
    color: TsukiTheme.accent
}
