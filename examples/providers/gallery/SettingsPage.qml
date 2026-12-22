import QtQuick
import QtQuick.Layouts
import Moonlight.Ui 1.0 as Ui

Page {
    id: page
    title: "Plugin settings"
    subtitle: "The same form Tsuki uses, with a local copy of the Luma levels example."
    signal notify(string message)
    readonly property alias firstControl: form.firstControl
    property var snapshot: ({
        id: "core.video-filter.levels", name: "Luma levels", revision: "preview",
        config: {enabled: true, direction: "Lighter", strength: 5}, overridden: [],
        settings: [
            {key: "enabled", kind: "boolean", label: "Adjust brightness", default: true},
            {key: "direction", kind: "choice", label: "Direction", choices: ["Lighter", "Darker"], default: "Lighter"},
            {key: "strength", kind: "integer", label: "Adjustment (%)", min: 0, max: 25, default: 5,
             help: "Shift the luma samples by this percentage of their full range."}
        ]
    })
    function savePreview() {
        snapshot = Object.assign({}, snapshot, {config: form.draft, overridden: Object.keys(form.overrides())})
        form.load(snapshot)
        page.notify("Saved in this preview only")
    }
    Sample {
        title: "SettingsForm"
        theme: page.theme
        Ui.SettingsForm {
            id: form
            objectName: "demoSettings"
            theme: page.theme
            Layout.fillWidth: true
            Component.onCompleted: load(page.snapshot)
            onAccepted: (save.enabled ? save : reset).forceActiveFocus()
            onNavigate: direction => {
                const items = controls().concat([reset, save]).filter(c => c.enabled)
                const current = items.findIndex(c => c.activeFocus)
                items[(current + direction + items.length) % items.length].forceActiveFocus()
            }
        }
        Flow {
            Layout.fillWidth: true
            spacing: 10
            Ui.Button { id: reset; objectName: "reset"; theme: page.theme; text: "Defaults"; onClicked: form.defaults() }
            Ui.Button { id: save; objectName: "save"; theme: page.theme; primary: true; enabled: form.canSave; text: "Save preview"; onClicked: page.savePreview() }
        }
    }
    Sample {
        theme: page.theme
        title: "PluginRow"
        Ui.PluginRow {
            theme: page.theme
            Layout.fillWidth: true
            name: page.snapshot.name
            version: "1.0.0"
            description: "Video filter"
            action: "Edit"
            onRequested: form.firstControl.forceActiveFocus()
        }
        Ui.Divider { theme: page.theme; Layout.fillWidth: true }
        Ui.Label { theme: page.theme; text: "Overrides to save" }
        Ui.Label {
            theme: page.theme
            text: JSON.stringify(form.overrides(), null, 2)
            color: theme.accent
            Layout.fillWidth: true
            wrapMode: Text.Wrap
        }
        Ui.Label {
            theme: page.theme
            role: "secondary"
            Layout.fillWidth: true
            text: "An empty object follows the provider defaults. Edits stay in memory until you close this gallery."
            wrapMode: Text.Wrap
        }
    }
}
