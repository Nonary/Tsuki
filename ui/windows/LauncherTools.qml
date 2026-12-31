pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Loaded by the trusted application in its own engine. No scene objects.
Window {
    id: host
    objectName: "launcherTools"
    required property var control
    required property var releases
    property bool gamepadConnected: false
    property int selected: 0
    property int lastAction: -1
    readonly property bool compact: width < 520 || height < 400
    title: qsTr("Launcher tools · Tsuki")
    color: TsukiTheme.canvas
    width: Math.min(640, Screen.desktopAvailableWidth)
    height: Math.min(680, Screen.desktopAvailableHeight)
    minimumWidth: 320
    minimumHeight: 220
    flags: Qt.Dialog | Qt.WindowTitleHint | Qt.WindowCloseButtonHint
    function markPhysicalInput(method) { LauncherNavigation.inputMethod = method; }
    function routePadButton(family, button) {
        return ({south: Qt.Key_Return, east: Qt.Key_Escape, up: Qt.Key_Up, down: Qt.Key_Down,
                 l: Qt.Key_PageUp, r: Qt.Key_PageDown})[button] || 0;
    }
    function state(on) { return on ? qsTr("On") : qsTr("Off"); }
    readonly property bool available: releases.stateName === "Available"
    readonly property string releaseState: ({
        Checking: qsTr("Checking…"), Current: qsTr("Up to date"), Failed: qsTr("Retry"),
        Unconfigured: qsTr("Unavailable"), Dismissed: qsTr("Dismissed")
    })[releases.stateName] || releases.version
    readonly property string scope: control.endpoint || qsTr("Default stream settings")
    readonly property var rows: [
        ["plugins", qsTr("Plugin settings"), qsTr("Open"), qsTr("Edit installed plugins in Tsuki’s own window.")],
        ["record", qsTr("Record frame timing"), state(control.recording),
         qsTr("%1. The change applies on the next stream. Recordings use disk space.").arg(scope)],
        ["export", qsTr("Export latest recording"), control.exporting ? qsTr("Exporting…") : "ZIP",
         qsTr("Review hardware and connection details before sharing. Nothing is uploaded."), !control.exporting],
        ["folder", qsTr("Diagnostics folder"), qsTr("Open"), qsTr("Show local recordings in your file manager.")],
        [available ? "download" : "check", available ? qsTr("Download update") : qsTr("Check for updates"),
         available ? releases.pendingVersion : releaseState,
         available ? qsTr("Open the release page in your browser.") : qsTr("Installed version %1").arg(releases.version),
         releases.stateName !== "Checking" && releases.stateName !== "Unconfigured"],
        ...(available ? [["dismiss", qsTr("Dismiss this update"), releases.pendingVersion, qsTr("Hide this release notification.")]] : []),
        ["automatic", qsTr("Automatic checks"), state(releases.automaticChecks), qsTr("Check for Tsuki updates once a day.")],
        ["preview", qsTr("Test versions"), state(releases.notifyPrereleases), qsTr("Include prereleases when checking for updates.")],
        ["guide", qsTr("Setup guide"), qsTr("Open"), qsTr("Open the Moonlight setup guide in your browser.")],
        ["community", qsTr("Community"), qsTr("Open"), qsTr("Open the Moonlight community page in your browser.")]
    ]
    function move(index) {
        selected = Math.max(0, Math.min(rows.length - 1, index));
        list.positionViewAtIndex(selected, ListView.Contain);
    }
    function choose(index) {
        move(index);
        const row = rows[selected];
        if (active && row[4] !== false) {
            lastAction = selected;
            control.activate(row[0]);
        }
    }
    onVisibleChanged: if (visible) {
        lastAction = -1;
        move(0);
        list.forceActiveFocus();
    }
    onRowsChanged: if (visible) Qt.callLater(() => host.move(host.selected))
    Shortcut { sequence: "Escape"; enabled: host.visible && host.active; onActivated: host.hide() }
    Shortcut { sequence: "F9"; enabled: host.visible && host.active; autoRepeat: false; onActivated: host.hide() }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: host.compact ? 10 : 20
        spacing: host.compact ? 6 : 10
        RowLayout {
            Layout.fillWidth: true
            Label {
                Layout.fillWidth: true
                text: qsTr("Launcher tools")
                color: TsukiTheme.text
                font.pixelSize: host.compact ? 19 : 24
                font.bold: true
                elide: Text.ElideRight
            }
            Button {
                objectName: "closeTools"
                text: qsTr("Close")
                focusPolicy: Qt.NoFocus
                onClicked: host.hide()
            }
        }
        ListView {
            id: list
            objectName: "launcherActions"
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 4
            model: host.rows
            focus: true
            keyNavigationEnabled: false
            onHeightChanged: if (host.visible) Qt.callLater(() => host.move(host.selected))
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { policy: list.contentHeight > list.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }
            Keys.onPressed: event => {
                switch (event.key) {
                case Qt.Key_Tab: case Qt.Key_Down: host.move(host.selected + 1); break;
                case Qt.Key_Backtab: case Qt.Key_Up: host.move(host.selected - 1); break;
                case Qt.Key_PageDown: host.move(host.selected + 4); break;
                case Qt.Key_PageUp: host.move(host.selected - 4); break;
                case Qt.Key_Home: host.move(0); break;
                case Qt.Key_End: host.move(host.rows.length - 1); break;
                case Qt.Key_Return: case Qt.Key_Enter: case Qt.Key_Space:
                    if (!event.isAutoRepeat) host.choose(host.selected);
                    break;
                default: return;
                }
                event.accepted = true;
            }
            delegate: ItemDelegate {
                id: item
                required property var modelData
                required property int index
                objectName: "tool_" + modelData[0]
                width: list.width - (list.contentHeight > list.height ? 14 : 0)
                height: host.compact ? 40 : 50
                focusPolicy: Qt.NoFocus
                highlighted: host.selected === index
                hoverEnabled: true
                enabled: modelData[4] !== false
                Accessible.name: modelData[1] + " " + modelData[2]
                Accessible.description: modelData[3]
                onClicked: host.choose(index)
                background: Rectangle {
                    color: item.highlighted ? TsukiTheme.selection : item.hovered ? TsukiTheme.raised : TsukiTheme.panel
                    radius: 6
                    border.color: item.highlighted ? TsukiTheme.focus : "transparent"
                }
                contentItem: RowLayout {
                    spacing: 8
                    Label {
                        Layout.fillWidth: true
                        text: item.modelData[1]
                        color: item.enabled ? TsukiTheme.text : TsukiTheme.disabled
                        elide: Text.ElideRight
                        font.pixelSize: host.compact ? 14 : 16
                    }
                    Label {
                        Layout.maximumWidth: item.width * 0.35
                        text: item.modelData[2]
                        color: item.enabled ? TsukiTheme.muted : TsukiTheme.disabled
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        font.pixelSize: host.compact ? 13 : 15
                    }
                }
            }
        }
        Label {
            Layout.fillWidth: true
            Layout.preferredHeight: host.compact ? 42 : 52
            color: TsukiTheme.muted
            wrapMode: Text.Wrap
            maximumLineCount: host.compact ? 2 : 3
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: (host.selected === host.lastAction && host.control.notice) || host.rows[host.selected]?.[3] || ""
        }
    }
}
