import QtQuick
import QtQuick.Layouts
import Streaming.Ui 1.0 as Ui

Page {
    id: page
    title: "Feedback"
    subtitle: "Try a retry action, a transient message and a confirmation dialog."
    readonly property Item popupParent: Window.window.contentItem
    readonly property bool confirming: dialog.visible
    signal notify(string message)
    signal browse()
    Sample {
        theme: page.theme
        title: "Notice  /  Badge"
        Ui.Notice {
            theme: page.theme
            property bool connected: false
            message: connected ? "PC connected" : "PC offline"
            tone: connected ? "success" : "warning"
            action: connected ? "Reset" : "Retry"
            onRequested: connected = !connected
            Layout.fillWidth: true
        }
        Flow {
            Layout.fillWidth: true
            spacing: 8
            Ui.Badge { theme: page.theme; text: "Ready"; tone: "success" }
            Ui.Badge { theme: page.theme; text: "Pending"; tone: "warning" }
            Ui.Badge { theme: page.theme; text: "Failed"; tone: "error" }
        }
    }
    Sample {
        theme: page.theme
        title: "ProgressBar  /  BusyIndicator"
        RowLayout {
            Ui.BusyIndicator { theme: page.theme; running: loading.checked }
            Ui.Switch { id: loading; objectName: "loading"; theme: page.theme; text: "Indeterminate"; checked: true }
        }
        Ui.ProgressBar { theme: page.theme; Layout.fillWidth: true; value: 0.65; indeterminate: loading.checked; Accessible.name: "Cover refresh" }
    }
    Sample {
        theme: page.theme
        title: "Toast  /  ConfirmDialog"
        Ui.Button { theme: page.theme; text: "Show notification"; onClicked: page.notify("Settings saved in the preview") }
        Ui.Button { theme: page.theme; objectName: "openConfirm"; text: "Reset layout…"; onClicked: dialog.open() }
        Ui.ConfirmDialog {
            id: dialog
            objectName: "confirmation"
            theme: page.theme
            parent: page.popupParent
            title: "Reset layout?"
            message: "This example only resets the feedback preview."
            confirmText: "Reset"
            onAccepted: { loading.checked = true; page.notify("Preview reset") }
        }
    }
    Sample {
        theme: page.theme
        title: "EmptyState"
        Ui.EmptyState {
            theme: page.theme
            Layout.fillWidth: true
            title: "No favorite games"
            description: "Pin a game to keep it here."
            action: "Browse library"
            onRequested: page.browse()
        }
    }
}
