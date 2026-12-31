import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: pane
    required property var editor
    readonly property var row: editor.row
    readonly property var sourceRow: (editor.manager.repositories || []).find(s => s.address === row.repo) || ({})
    property alias advancedControl: toggle
    property alias updateControl: updateButton
    property alias removeControl: removeButton
    spacing: editor.px(12)

    PluginCopy {
        role: "secondary"
        text: [pane.row.publisher, pane.row.version ? qsTr("Version %1").arg(pane.row.version) : ""].filter(Boolean).join("  ·  ")
        visible: !!text
    }
    PluginAccess { plugin: pane.row; objectName: "pluginDetailsAccess" }
    PluginCopy { text: pane.row.description || ""; visible: !!text }
    PluginCopy {
        text: pane.row.details || ""; role: "secondary"
        visible: !!text && text !== pane.row.description
    }
    PluginCopy {
        role: "caption"
        text: qsTr("Collection: %1").arg(pane.row.repoName || pane.sourceRow.name || qsTr("Unknown collection"))
    }
    PluginCopy {
        visible: !!text; role: "secondary"; color: TsukiTheme.warning
        objectName: "pluginDetailsIssue"
        text: pane.row.reason || (pane.editor.availableDetails && !pane.editor.canInstall ? qsTr("This plugin cannot be installed on this device.") : "")
    }
    PluginCopy {
        objectName: "pluginLocalPlayback"
        role: "secondary"
        visible: pane.row.contract === "session-hooks/1"
        text: qsTr("Eligible sandbox audio, video or timing effects run automatically during local playback. Additional access may need confirmation.")
    }
    PluginDependencies { row: pane.row; editor: pane.editor }
    RowLayout {
        Layout.fillWidth: true
        visible: pane.editor.installedPlugin
        ConsoleButton {
            id: updateButton
            visible: pane.row.updateAvailable === true
            enabled: pane.row.updateCompatible !== false
            objectName: "pluginUpdate"
            text: qsTr("Update plugin")
            onClicked: pane.editor.startOperation("update", [pane.row.id])
        }
        ConsoleButton {
            id: removeButton
            objectName: "pluginUninstall"
            text: qsTr("Uninstall…")
            onClicked: pane.editor.showScreen("remove", "details")
        }
    }
    PluginCopy {
        visible: pane.row.updateAvailable === true && pane.row.updateCompatible === false && !!text
        role: "secondary"; color: TsukiTheme.warning
        text: pane.row.updateReason || ""
    }
    ConsoleButton {
        id: toggle
        objectName: "pluginAdvanced"; textOnly: true
        text: pane.editor.advanced ? qsTr("Hide technical details") : qsTr("Technical details")
        onClicked: pane.editor.toggleAdvanced()
    }
    Repeater {
        model: !pane.editor.advanced ? [] : [
            [qsTr("Identifier"), pane.row.id], [qsTr("Contract"), pane.row.contract],
            [qsTr("Platforms"), (pane.row.platforms || []).join(", ")],
            [qsTr("Requires Tsuki"), pane.row.min_version],
            [qsTr("Dependencies"), Array.isArray(pane.row.dependencies) ? pane.row.dependencies.join(", ") : ""],
            [qsTr("Source"), pane.row.repo], [qsTr("Package SHA-256"), pane.row.sha256]
        ]
        delegate: ColumnLayout {
            required property var modelData
            Layout.fillWidth: true; visible: !!modelData[1]; spacing: 0
            PluginCopy { role: "caption"; text: parent.modelData[0] }
            PluginCopy { role: "secondary"; text: parent.modelData[1] || "" }
        }
    }
}
