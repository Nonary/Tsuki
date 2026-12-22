import QtQuick
import "ConsoleStyle.js" as Style

// Do not allocate a shader or decode another thumbnail for an empty shelf or
// a software renderer. The reference uses the solid window color in both cases.
Item {
    id: backdrop
    property url artwork
    property bool reducedMotion: false
    property url settledArtwork
    clip: true
    onArtworkChanged: settle.restart()
    Timer {
        id: settle
        interval: backdrop.reducedMotion ? 0 : 150
        onTriggered: backdrop.settledArtwork = backdrop.artwork
    }
    Loader {
        anchors.fill: parent
        active: backdrop.visible && GraphicsInfo.api !== GraphicsInfo.Software &&
                backdrop.settledArtwork.toString() !== "" && !Style.placeholder(backdrop.settledArtwork)
        source: "effects/ConsoleBackdropBlur.qml"
        onLoaded: item.artwork = Qt.binding(() => backdrop.settledArtwork)
    }
}
