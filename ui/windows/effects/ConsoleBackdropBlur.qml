import QtQuick 2.9
import QtQuick.Effects
import ".."

Item {
    id: blurLayer
    property url artwork: ""

    Image {
        id: sourceImage
        anchors.fill: parent
        source: blurLayer.artwork
        sourceSize.width: 960
        sourceSize.height: 640
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        visible: false
    }

    MultiEffect {
        anchors.fill: parent
        source: sourceImage
        blurEnabled: true
        blur: 1
        blurMax: 64
        autoPaddingEnabled: false
    }

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "#900c172a" }
            GradientStop { position: 0.51; color: "#d90c172a" }
            GradientStop { position: 1; color: TsukiTheme.canvas }
        }
    }
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: "#990c172a" }
            GradientStop { position: 0.25; color: "#000c172a" }
            GradientStop { position: 0.9; color: TsukiTheme.canvas }
        }
    }
}
