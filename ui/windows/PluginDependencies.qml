import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: pane
    required property var row
    property var editor: null
    readonly property var dependencies: row.dependencyStatus || []
    readonly property var delegated: Object.keys(row.delegated || {})
    Layout.fillWidth: true
    spacing: 4
    visible: dependencies.length > 0 || delegated.length > 0 || !!row.dependencyError

    PluginCopy {
        text: pane.row.dependencyError || ""
        visible: !!text
        color: TsukiTheme.warning
    }
    Repeater {
        model: pane.delegated
        PluginCopy {
            required property string modelData
            role: "secondary"
            text: qsTr("%1 handled by %2").arg(modelData).arg(pane.row.delegated[modelData])
        }
    }
    Repeater {
        model: pane.dependencies
        ColumnLayout {
            id: dep
            required property var modelData
            readonly property string url: modelData.source || ""
            readonly property bool valid: /^https:\/\/github\.com\/[a-zA-Z0-9-]+\/[a-zA-Z0-9_.-]+(\/blob\/[a-zA-Z0-9_.\/-]+\.json)?$/.test(url)
                && !url.split("/").some(part => part === "." || part === "..")
            readonly property string repo: url.split("/blob/")[0]
            readonly property string feed: repo + "/releases/latest/download/"
            readonly property var candidate: pane.editor && (pane.editor.manager.available || []).find(p => p.source === url)
            Layout.fillWidth: true
            spacing: 2
            PluginCopy {
                objectName: "pluginDependency_" + pane.row.id
                role: "secondary"
                wrapMode: Text.WrapAnywhere
                text: (dep.modelData.optional ? qsTr("Optional") : qsTr("Required")) + "  ·  " +
                      dep.url.replace("https://github.com/", "") + " " + dep.modelData.requirement +
                      "  ·  " + dep.modelData.status + (dep.modelData.version ? " " + dep.modelData.version : "")
            }
            Flow {
                Layout.fillWidth: true
                spacing: 6
                ConsoleButton {
                    text: qsTr("View on GitHub")
                    visible: dep.valid
                    textOnly: true
                    onClicked: if (dep.valid) Qt.openUrlExternally(dep.url)
                }
                ConsoleButton {
                    objectName: "pluginRelease_" + pane.row.id
                    visible: dep.valid && dep.modelData.status === "missing" && !dep.modelData.optional
                    text: !pane.editor ? qsTr("View releases") : dep.candidate ? qsTr("Review plugin") : qsTr("Review release source")
                    onClicked: {
                        if (!dep.valid) return;
                        if (!pane.editor) { Qt.openUrlExternally(dep.repo + "/releases"); return; }
                        if (dep.candidate) {
                            pane.editor.row = dep.candidate;
                            pane.editor.installedPlugin = false;
                            pane.editor.settingsPage = null;
                            pane.editor.showScreen("details");
                        } else {
                            pane.editor.startOperation("preview", [dep.feed]);
                        }
                    }
                }
            }
        }
    }
}
