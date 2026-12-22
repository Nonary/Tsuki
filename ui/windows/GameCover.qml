import QtQuick
import "ConsoleStyle.js" as Style

// A missing or failed cover is a playable app, too. Give each title a stable
// color, so artwork arriving for other games never changes its appearance.
Rectangle {
    id: poster
    required property string title
    property url artwork
    property bool featured: false
    readonly property bool hasArtwork: image.status === Image.Ready
    readonly property bool desktop: title.toLowerCase() === "desktop"
    readonly property bool compact: width < 90
    color: TsukiTheme.surface
    implicitWidth: height * Style.coverRatio
    Image {
        id: image
        anchors.fill: parent
        source: Style.placeholder(poster.artwork) ? "" : poster.artwork
        sourceSize.width: 365; sourceSize.height: 507
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        Accessible.ignored: true
    }
    Loader {
        anchors.fill: parent
        active: !poster.hasArtwork
        sourceComponent: Rectangle {
            gradient: Gradient {
                GradientStop { position: 0; color: TsukiTheme.raised }
                GradientStop { position: 1; color: TsukiTheme.surface }
            }
            MaterialIcon {
                anchors.horizontalCenter: parent.horizontalCenter
                y: Math.round(parent.height * 0.35 - height / 2)
                size: Math.round(parent.width * 0.36)
                name: poster.desktop ? "monitor" : "sports_esports"
                color: TsukiTheme.caption
            }
            ConsoleText {
                anchors.horizontalCenter: parent.horizontalCenter
                y: Math.min(parent.height * 0.55, parent.height - height - 4)
                width: parent.width * 0.9
                text: poster.title
                textFormat: Text.PlainText
                font.pixelSize: Math.max(11, Math.min(Style.typeSize(poster.featured || parent.width > 200 ? "title" : "body", poster.Window.window), Math.round(parent.width * 0.14)))
                font.weight: Font.DemiBold
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                maximumLineCount: poster.compact ? 2 : 3; elide: Text.ElideRight
            }
        }
    }
}
