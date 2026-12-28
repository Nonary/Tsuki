import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id: root
    property var settingsNavigation: null
    spacing: 0
    readonly property string defaultMode: ["osx", "macos"].includes(Qt.platform.os) ? "windowed" : "fullscreen"
    property string savedMode: defaultMode
    property bool vsync: true
    property bool pacing: false
    property bool vrr: false
    property bool ultraLowLatency: false
    readonly property bool requestUltraLowLatency: vsync && ultraLowLatency
    readonly property bool adaptive: vrr || requestUltraLowLatency
    readonly property string effectiveMode: adaptive ? "borderless" : savedMode
    // SDL uses desktop fullscreen for both adaptive and fullscreen playback.
    readonly property string sdlPresentation: "--presentation=" + effectiveMode + "," + (vsync ? 1 : 0) + "," + (vsync && pacing ? 1 : 0)
    readonly property string request: [savedMode, vsync ? 1 : 0, pacing && vsync && !vrr ? 1 : 0].join(",")
    readonly property bool editing: display.popup.visible
    readonly property var rows: [display, sync, ultra, pace]
    signal edited
    function restore(profile) {
        savedMode = ["fullscreen", "borderless", "windowed"].includes(profile.display) ? profile.display : defaultMode;
        vsync = profile.vsync !== false;
        pacing = profile.pacing === true;
        ultraLowLatency = profile.ultraLowLatency === true;
    }
    ConsoleSettingRow {
        settingsNavigation: root.settingsNavigation
        Layout.fillWidth: true
        editorFocusStop: true
        description: root.adaptive ? qsTr("VRR and Ultra Low Latency use borderless windowed mode. Your saved display mode still applies when both are off.") : qsTr("Fullscreen generally provides the best performance, but borderless windowed may work better with Alt+Tab, screenshot tools, and on-screen overlays.")
        labelItem: ConsoleText { text: qsTr("Display mode") }
        editor: AutoResizingComboBox {
            id: display
            textRole: "label"
            valueRole: "key"
            enabled: !root.adaptive
            model: [
                {
                    label: qsTr("Fullscreen"),
                    key: "fullscreen"
                },
                {
                    label: qsTr("Borderless windowed"),
                    key: "borderless"
                },
                {
                    label: qsTr("Windowed"),
                    key: "windowed"
                }
            ]
            currentIndex: model.findIndex(option => option.key === root.effectiveMode)
            onActivated: {
                root.savedMode = currentValue;
                root.edited();
            }
        }
    }
    ConsoleCheckBox {
        settingsNavigation: root.settingsNavigation
        id: sync
        objectName: "vsyncRow"
        Layout.fillWidth: true
        text: qsTr("V-Sync")
        description: qsTr("Synchronize presentation to reduce tearing. Turning this off can reduce delay.")
        checked: root.vsync
        onToggled: {
            root.vsync = checked;
            root.edited();
        }
    }
    ConsoleCheckBox {
        settingsNavigation: root.settingsNavigation
        id: ultra
        objectName: "ultraLowLatencyRow"
        Layout.fillWidth: true
        enabled: root.vsync
        checked: root.ultraLowLatency
        text: qsTr("Ultra Low Latency")
        description: Qt.platform.os === "linux"
            ? qsTr("Use Wayland presentation feedback to keep only one frame pending. Works on fixed-refresh displays. Reconnect to apply.")
            : qsTr("Use native low-latency presentation where supported. On fixed-refresh Windows displays with V-Sync, wait for the previous frame to be displayed before submitting another once display feedback is available. VRR is not required. Reconnect to apply.")
        onToggled: {
            root.ultraLowLatency = checked;
            root.edited();
        }
    }
    ConsoleCheckBox {
        settingsNavigation: root.settingsNavigation
        id: pace
        Layout.fillWidth: true
        text: qsTr("Frame pacing")
        objectName: "framePacingRow"
        enabled: root.vsync && !root.vrr
        checked: enabled && root.pacing
        description: qsTr("Schedule frames on a fixed-refresh display. Requires V-Sync and does not apply to VRR.")
        onToggled: {
            root.pacing = checked;
            root.edited();
        }
    }
}
