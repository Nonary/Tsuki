// A complete launcher-ui/1 example for browsing settings. No stock scene imports.
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ApplicationWindow {
    id: shell
    required property var cliRequest
    required property var launcherPreferences
    required property var launcherUpdates
    property bool sessionOwnsInput: false
    property bool gamepadConnected: false
    readonly property var plugins: backend.plugins
    readonly property var pages: plugins.settingsPages
    readonly property var own: pages.find(p => p.id === "core.launcher-ui.settings")
    readonly property bool compact: own?.config.compact ?? false
    width: 640; height: 460
    minimumWidth: 360; minimumHeight: 260
    visible: true
    title: qsTr("Plugin preferences")
    color: "#0d1928"

    function markPhysicalInput(method) {}
    function routePadButton(family, button) {
        return ({south: Qt.Key_Return, up: Qt.Key_Up, down: Qt.Key_Down})[button] || 0;
    }
    function smokeShelf() { return !!plugins && typeof plugins.showSettings === "function"; }
    Component.onCompleted: plugins.run("state", [])

    ColumnLayout {
        anchors.fill: parent; anchors.margins: 24; spacing: 12
        Label { text: qsTr("Plugin preferences"); color: "#f4f8ff"; font.pixelSize: 26; font.bold: true }
        Label {
            visible: !!text; Layout.fillWidth: true
            text: plugins.busy ? qsTr("Reading preferences…") : plugins.ok ? "" : plugins.message
            textFormat: Text.PlainText; wrapMode: Text.Wrap; color: "#ffda94"
        }
        ListView {
            id: list
            Layout.fillWidth: true; Layout.fillHeight: true
            clip: true; focus: true; spacing: 6
            model: shell.pages
            ScrollBar.vertical: ScrollBar {}
            Keys.onReturnPressed: if (currentItem) currentItem.clicked()
            delegate: ItemDelegate {
                id: row
                required property int index
                required property var modelData
                width: list.width - 12
                height: shell.compact ? 46 : 68
                hoverEnabled: true
                background: Rectangle {
                    color: row.hovered || row.ListView.isCurrentItem ? "#224161" : "#172a41"
                    radius: 7
                }
                contentItem: RowLayout {
                    Label {
                        Layout.fillWidth: true; text: row.modelData.name; textFormat: Text.PlainText
                        elide: Text.ElideRight; color: "#f4f8ff"; font.pixelSize: 17
                    }
                    Label { text: qsTr("Edit  ›"); color: "#89dafc"; font.pixelSize: 15 }
                }
                onClicked: {
                    list.currentIndex = index;
                    shell.plugins.showSettings(modelData.id);
                }
            }
        }
        RowLayout {
            Button { text: qsTr("All settings"); onClicked: shell.plugins.showSettings() }
            Button {
                text: shell.compact ? qsTr("Use standard rows") : qsTr("Use compact rows")
                enabled: !!shell.own?.revision && !shell.plugins.busy
                onClicked: {
                    const page = shell.own;
                    // This page has just one key. Clear its pin to restore the default.
                    const overrides = shell.compact ? {} : {compact: true};
                    shell.plugins.run("save-settings", [page.id, page.revision, JSON.stringify(overrides)]);
                }
            }
        }
    }
}
