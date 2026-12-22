import QtQuick
import QtQuick.Controls

BusyIndicator {
    id: indicator
    running: visible
    padding: 2
    Accessible.ignored: true
    contentItem: Item {
        Repeater {
            model: 8
            delegate: Item {
                required property int index
                anchors.fill: parent
                rotation: index * 45
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width * 0.14; height: parent.height * 0.28
                    radius: width / 2
                    color: TsukiTheme.accent; opacity: 0.2 + parent.index * 0.11
                }
            }
        }
        RotationAnimator on rotation {
            from: 0; to: 360; duration: 1350
            loops: Animation.Infinite
            running: indicator.running && indicator.visible &&
                     !(indicator.Window.window && indicator.Window.window.reducedMotion)
        }
    }
}
