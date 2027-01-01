import QtQuick

Rectangle {
    property bool subdued: false
    color: TsukiTheme.canvas
    Image {
        anchors.right: parent.right; anchors.top: parent.top
        // Fit the original landscape without distorting the moon on narrow or ultrawide windows.
        width: Math.min(parent.width * 0.69, parent.height * 0.77 * 1080 / 680)
        height: width * 680 / 1080
        source: "assets/plugin-night.svg"
        sourceSize: Qt.size(Math.round(width), Math.round(height))
        fillMode: Image.Stretch
        Accessible.ignored: true
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: TsukiTheme.canvas }
                GradientStop { position: 0.43; color: Qt.alpha(TsukiTheme.canvas, 0) }
            }
        }
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.alpha(TsukiTheme.canvas, 0.71) }
                GradientStop { position: 0.30; color: Qt.alpha(TsukiTheme.canvas, 0) }
                GradientStop { position: 0.50; color: Qt.alpha(TsukiTheme.canvas, 0.125) }
                GradientStop { position: 0.85; color: Qt.alpha(TsukiTheme.canvas, 0.93) }
                GradientStop { position: 1; color: TsukiTheme.canvas }
            }
        }
    }
    Rectangle {
        anchors.fill: parent
        visible: parent.subdued
        color: TsukiTheme.canvas
        opacity: 0.55
    }
}
