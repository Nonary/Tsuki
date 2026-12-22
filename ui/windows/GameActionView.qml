import QtQuick 2.0
import QtQuick.Controls 2.2
import QtQuick.Window 2.2
import "ConsoleStyle.js" as Style

Item {
    id: view
    objectName: "gameActionView"
    property string appName
    property url artwork
    property string warningText
    property string status
    property string compactStatus
    property string disconnectHint
    property bool showSpinner
    property bool largeLayout: false
    property bool reducedMotion: false

    // The same entrance follows the game through start, resume and quit.
    NumberAnimation {
        id: entrance
        target: view; property: "scale"; from: 0.985; to: 1
        duration: 150; easing.type: Easing.OutCubic
    }
    onVisibleChanged: if (visible && !view.reducedMotion) entrance.restart()
    Component.onCompleted: if (visible && !view.reducedMotion) entrance.restart()

    Loader {
        anchors.fill: parent
        active: view.largeLayout && view.visible
        sourceComponent: FullscreenLaunchView {
            title: view.appName
            warningText: view.warningText
            artwork: view.artwork
            status: view.status
            disconnectHint: view.disconnectHint
            showSpinner: view.showSpinner
        }
    }

    Item {
        objectName: "compactLaunchView"
        anchors.fill: parent
        visible: !view.largeLayout

        StreamWarningCard {
            id: warning
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: Style.px(16, Window.window)
            width: Math.min(parent.width * 0.9, Style.px(860, Window.window))
            uiScale: Math.max(0.875, Style.windowScale(Window.window))
            message: view.warningText
        }

        Item {
            id: compactBody
            anchors.top: warning.visible ? warning.bottom : parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.topMargin: warning.visible ? Style.px(8, Window.window) : 0

            Item {
                anchors.fill: parent
                anchors.bottomMargin: hint.visible ? hint.height + hint.anchors.bottomMargin : 0

                Column {
                    anchors.centerIn: parent
                    width: parent.width * 0.85
                    spacing: Style.px(12, Window.window)

                    LaunchPoster {
                        objectName: "compactGameArtwork"
                        anchors.horizontalCenter: parent.horizontalCenter
                        artwork: view.artwork
                        width: Style.px(115, Window.window)
                        height: Math.min(Style.px(150, Window.window), compactBody.height * 0.30)
                    }
                    Label {
                        color: TsukiTheme.text
                        textFormat: Text.PlainText
                        text: view.appName
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        font.family: TsukiTheme.displayFace
                        font.pixelSize: Style.typePx(36, Window.window)
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: Style.px(8, Window.window)

                        GameProgressSpinner {
                            objectName: "compactGameProgress"
                            anchors.verticalCenter: parent.verticalCenter
                            width: Style.px(28, Window.window)
                            height: width
                            visible: view.showSpinner
                        }
                        Label {
                            objectName: "compactGameStatus"
                            textFormat: Text.PlainText
                            width: Math.min(implicitWidth, compactBody.width * 0.72)
                            color: TsukiTheme.muted
                            text: view.compactStatus
                            font.pixelSize: Style.typeSize("body", Window.window)
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }
                    }
                }
            }

            Label {
                id: hint
                visible: text.length > 0
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Style.px(24, Window.window)
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width * 0.85
                horizontalAlignment: Text.AlignHCenter
                font.pixelSize: Style.typeSize("body", Window.window)
                verticalAlignment: Text.AlignVCenter
                color: TsukiTheme.muted
                text: view.disconnectHint

                wrapMode: Text.Wrap
            }
        }
    }
}
