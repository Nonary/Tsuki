import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: root
    spacing: 0
    property var settingsNavigation: null
    property var values: [0, 1000, 9950, 120, 500, 1]
    readonly property bool active: values[0] === 1
    // Keep saved VRR preferences for reconnect, never attach them to fixed playback.
    readonly property string request: active ? values.join(",") : "0"
    readonly property var rows: active ? [vrr, ...timing.rows, judder] : [vrr]
    signal edited(string settings, bool rateModeChanged)

    function restore(text) {
        // Ignore the retired seventh (Absorb) flag in existing profiles.
        const next = text.split(",").slice(0, 6).map(Number);
        // Recognize the two former Linux presets without rewriting custom windows.
        if (Qt.platform.os === "linux" && next[4] === 500 &&
                ((next[1] === 500 && next[2] === 9900 && next[3] === 60) ||
                 (next[1] === 4000 && next[2] === 9995 && next[3] === 300)))
            next[3] = 120;
        values = next;
    }
    function change(index, value) {
        if (values[index] === value) return;
        const next = values.slice();
        next[index] = value;
        values = next;
        edited(next.join(","), index === 0);
    }
    function preset(mode) {
        const presets = [[4000, 9995, timing.smoothHistory, 500], [1000, 9950, 120, 500],
                         [500, 9900, timing.lowHistory, 500]];
        values = [values[0], ...presets[mode], values[5]];
        edited(values.join(","), false);
    }

    ConsoleCheckBox {
        id: vrr
        objectName: "enableVrr"
        Layout.fillWidth: true
        settingsNavigation: root.settingsNavigation
        text: qsTr("VRR")
        description: qsTr("Use variable refresh in borderless fullscreen when supported. The maximum frame rate moves below refresh (for example, 116 FPS at 120 Hz). Custom rates are preserved. V-Sync can be turned off, but this may show tearing.")
        checked: root.active
        onToggled: root.change(0, checked ? 1 : 0)
    }
    VrrTimingSettings {
        id: timing
        Layout.fillWidth: true
        visible: root.active
        settingsNavigation: root.settingsNavigation
        bufferPerMille: root.values[1]
        targetHundredths: root.values[2]
        historySeconds: root.values[3]
        toleranceUs: root.values[4]
        onPresetPicked: mode => root.preset(mode)
        onBufferEdited: value => root.change(1, value)
        onTargetEdited: value => root.change(2, value)
        onHistoryEdited: value => root.change(3, value)
        onToleranceEdited: value => root.change(4, value)
    }
    ConsoleCheckBox {
        id: judder
        objectName: "reduceJudder"
        Layout.fillWidth: true
        visible: root.active
        settingsNavigation: root.settingsNavigation
        text: qsTr("Smooth VRR timing")
        description: qsTr("Smooth small changes in host frame timing without generating frames. This can add a little delay. Reconnect to apply.")
        checked: root.values[5] === 1
        onToggled: root.change(5, checked ? 1 : 0)
    }
}
