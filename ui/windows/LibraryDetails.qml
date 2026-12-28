import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "ConsoleStyle.js" as Style

// Keep focus and Back navigation inside the details page. Its poster and
// stream actions share the browser's selection and requested settings.
NavigableDialog {
    id: details
    required property var game
    required property string hostName
    required property string directId
    required property bool sleepAvailable
    required property int streamWidth
    required property int streamHeight
    required property int fps
    required property int kbps
    required property bool hdr
    property bool demo: false
    property bool hosted: false
    property var launchModel: ({actions: []})
    // A provider can name the default action without duplicating Play.
    readonly property var primaryAction: launchModel.actions.find(action => action.primary && action.available)
    function actionText(action) {
        return game && game.running && action.resume ? action.resume : action.label;
    }
    signal launchAction(var action)
    signal quitSessionRequested()
    signal playRequested()
    signal directRequested()
    signal hideRequested()
    signal settingsRequested()
    signal sleepRequested()

    anchors.centerIn: parent
    width: parent.width; height: parent.height
    padding: 0; topPadding: 0
    tabNavigation: false
    header: Item { visible: false }
    footer: Item { visible: false }
    background: Item { }
    Overlay.modal: Item { }
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    readonly property string gameName: game ? game.name : ""
    readonly property string cover: game ? game.boxart || "" : ""

    function step(item, delta) {
        const extra = [];
        for (let i = 0; i < launchActions.count; ++i)
            extra.push(launchActions.itemAt(i));
        const rows = [play, ...extra, quitSession, direct, hide, settings, sleep].filter(row => row && row.visible && row.enabled);
        const index = rows.indexOf(item) + delta;
        if (index < 0) close();
        else if (index < rows.length) rows[index].forceActiveFocus();
        else detailScroll.contentY = Math.max(0, detailScroll.contentHeight - detailScroll.height);
    }
    component ActionRow: ConsoleButton {
        id: action
        width: parent.width
        textOnly: true; textAlignment: Text.AlignLeft
        Keys.onUpPressed: details.step(action, -1)
        Keys.onDownPressed: details.step(action, 1)
        Keys.onMenuPressed: details.close()
        onActiveFocusChanged: if (activeFocus) detailScroll.reveal(action)
    }
    contentItem: Item {
        id: body
        clip: true
        readonly property int gap: Style.gutter(details.hostWindow)
        readonly property int contentSpan: Math.min(Style.px(1210, details.hostWindow), width - 2 * gap)
        readonly property int leftEdge: Math.round((width - contentSpan) / 2)
        Column {
            id: art
            x: body.leftEdge
            width: body.contentSpan * 0.38
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.px(14, details.hostWindow)
            GameCover {
                id: poster
                anchors.horizontalCenter: parent.horizontalCenter
                height: Math.min(art.width / Style.coverRatio, body.height - backButton.height - art.spacing - Style.px(38, details.hostWindow))
                title: details.gameName
                artwork: details.cover
                featured: true
            }
            ConsoleButton {
                id: backButton
                objectName: "gameDetailsBack"
                anchors.horizontalCenter: parent.horizontalCenter
                textOnly: true; text: qsTr("‹  Back to library")
                focusPolicy: Qt.NoFocus
                onClicked: details.close()
            }
        }
        Flickable {
            id: detailScroll
            objectName: "gameDetailsScroll"
            anchors.verticalCenter: parent.verticalCenter
            x: art.x + art.width + body.gap
            width: body.leftEdge + body.contentSpan - x
            height: Math.min(contentHeight, parent.height - Style.px(38, details.hostWindow))
            contentWidth: width; contentHeight: detailColumn.height
            clip: true; boundsBehavior: Flickable.StopAtBounds
            function reveal(item) {
                if (item.y < contentY) contentY = item.y;
                else if (item.y + item.height > contentY + height) contentY = item.y + item.height - height;
            }
            Column {
                id: detailColumn
                width: detailScroll.width - Style.px(16, details.hostWindow); spacing: Style.px(7, details.hostWindow)
                ConsoleText {
                    width: parent.width; text: details.gameName; textFormat: Text.PlainText
                    font.family: TsukiTheme.displayFace; font.pixelSize: Style.typePx(40, details.hostWindow)
                    Accessible.role: Accessible.Heading
                    wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                }
                ConsoleText {
                    width: parent.width; role: "secondary"; text: details.hostName; textFormat: Text.PlainText
                    elide: Text.ElideRight; bottomPadding: Style.px(16, details.hostWindow)
                }
                ActionRow {
                    id: play
                    objectName: details.primaryAction ? details.primaryAction.id : "gamePlayButton"
                    iconName: details.primaryAction ? details.primaryAction.icon : "play"
                    primary: true
                    height: Style.px(58, details.hostWindow)
                    textAlignment: Text.AlignHCenter
                    text: details.primaryAction ? details.actionText(details.primaryAction)
                          : details.launchModel.play ? details.launchModel.play
                          : details.game && details.game.running ? qsTr("Resume") : qsTr("Play")
                    enabled: !!details.game
                    onClicked: {
                        if (details.primaryAction) details.launchAction(details.primaryAction);
                        else details.playRequested();
                    }
                }
                ConsoleText {
                    visible: !!details.launchModel.message
                    width: parent.width; text: details.launchModel.message || ""; role: "secondary"
                    textFormat: Text.PlainText; wrapMode: Text.Wrap
                }
                Repeater {
                    id: launchActions
                    model: details.launchModel.actions.filter(action => !action.primary)
                    delegate: ActionRow {
                        required property var modelData
                        objectName: modelData.id
                        visible: !!modelData.available && (!modelData.appId ||
                            (details.game && modelData.appId === details.game.appid))
                        iconName: modelData.icon
                        text: details.actionText(modelData)
                        onClicked: details.launchAction(modelData)
                    }
                }
                ActionRow {
                    id: quitSession
                    objectName: "gameQuitHostButton"
                    iconName: "error_outline"
                    visible: !details.demo && !details.hosted && !!details.game && details.game.running
                    text: details.launchModel.quit || qsTr("Quit host game…")
                    onClicked: details.quitSessionRequested()
                }
                ActionRow {
                    id: direct
                    iconName: details.game && details.game.appid === details.directId ? "toggle_on" : "toggle_off"
                    visible: !details.demo && !details.hosted
                    text: qsTr("Direct launch") + (details.game && details.game.appid === details.directId ? qsTr(" · On") : qsTr(" · Off"))
                    enabled: !!details.game && !details.game.hidden
                    onClicked: details.directRequested()
                }
                ActionRow {
                    id: hide
                    iconName: "visibility"
                    visible: !details.demo
                    objectName: "hideGameButton"
                    text: details.game && details.game.hidden ? qsTr("Show in library") : qsTr("Hide from library")
                    enabled: !!details.game && !details.game.running && details.game.appid !== details.directId
                    onClicked: details.hideRequested()
                }
                ActionRow {
                    id: settings
                    iconName: "tune"; visible: !details.demo
                    text: qsTr("Stream settings")
                    onClicked: details.settingsRequested()
                }
                ActionRow {
                    id: sleep
                    objectName: "hostSleepAction"
                    iconName: "brightness_3"
                    visible: details.sleepAvailable; text: qsTr("Sleep PC"); onClicked: details.sleepRequested()
                }
                InkLine { width: parent.width; height: 3; gold: true; opacity: 0.55 }
                GridLayout {
                    visible: !details.demo
                    columns: width >= Style.typePx(488, details.hostWindow) ? 4 : 2
                    width: parent.width
                    columnSpacing: Style.px(14, details.hostWindow); rowSpacing: Style.px(5, details.hostWindow)
                    ConsoleText { Layout.fillWidth: true; role: "secondary"; text: qsTr("Resolution") }
                    ConsoleText { role: "secondary"; color: TsukiTheme.text; text: qsTr("%1 × %2").arg(details.streamWidth).arg(details.streamHeight) }
                    ConsoleText { Layout.fillWidth: true; role: "secondary"; text: qsTr("Frame rate") }
                    ConsoleText { role: "secondary"; color: TsukiTheme.text; text: qsTr("%1 FPS").arg(details.fps) }
                    ConsoleText { Layout.fillWidth: true; role: "secondary"; text: qsTr("Bitrate") }
                    ConsoleText { role: "secondary"; color: TsukiTheme.text; text: qsTr("%1 Mbps").arg(details.kbps / 1000) }
                    ConsoleText { Layout.fillWidth: true; role: "secondary"; text: qsTr("HDR") }
                    ConsoleText { role: "secondary"; color: TsukiTheme.text; text: details.hdr ? qsTr("On") : qsTr("Off") }
                }
                ConsoleText {
                    width: parent.width; role: "caption"; wrapMode: Text.Wrap; topPadding: Style.px(6, details.hostWindow)
                    text: details.demo ? qsTr("10-second local video test: 4K60 H.264 color bars with a moving white marker. No network connection is used.") : qsTr("Requested settings. The negotiated stream mode may differ.")
                }
            }
            ScrollBar.vertical: ScrollBar { }
        }
    }
    onOpened: {
        detailScroll.contentY = 0;
        (play.enabled ? play : direct.enabled ? direct : settings).forceActiveFocus();
    }
}
