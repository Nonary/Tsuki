import QtQuick
import "ConsoleStyle.js" as Style

Image {
    id: poster
    property url artwork
    source: Style.placeholder(artwork) ? "" : artwork
    fillMode: Image.PreserveAspectFit
    visible: status === Image.Ready
    asynchronous: true
    Accessible.ignored: true

    // Host images can be landscape or square. Frame the paint, not the slot.
    InkFrame {
        anchors.centerIn: parent
        weight: Math.max(3, Math.min(8, Math.round(poster.paintedWidth * 0.02)))
        width: poster.paintedWidth + weight
        height: poster.paintedHeight + weight
        gold: true
    }
}
