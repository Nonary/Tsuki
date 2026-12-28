import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: root
    spacing: 0
    property var settingsNavigation: null
    property int streamFps: 120
    property var values: [0, "8ms", 9950, 120, 500, 1]
    // Bare numbers are saved thousandths of a frame. Keep custom profiles
    // rate-relative until their owner explicitly changes the allowance.
    readonly property bool legacyBuffer: typeof values[1] === "number"
    readonly property bool active: values[0] === 1
    // Keep saved VRR preferences for reconnect, never attach them to fixed playback.
    readonly property string request: active ? values.join(",") : "0"
    readonly property var rows: active ? [vrr, ...timing.rows, judder] : [vrr]
    signal edited(string settings, bool rateModeChanged)

    function restore(text) {
        // Ignore the retired seventh (Absorb) flag in existing profiles.
        const next = text.split(",").slice(0, 6).map((v, i) =>
            i === 1 && v.endsWith("ms") ? v : Number(v));
        const oldPreset = [500, 1000, 4000].indexOf(next[1]);
        if (oldPreset >= 0) {
            const preset = timing.presets[oldPreset];
            const oldWindow = Qt.platform.os === "linux" &&
                ((oldPreset === 0 && next[3] === 60) || (oldPreset === 2 && next[3] === 300));
            if (next[2] === preset[1] && (next[3] === preset[2] || oldWindow) && next[4] === preset[3]) {
                next[1] = preset[0] + "ms";
                next[3] = preset[2];
            }
        }
        values = next;
    }
    function change(index, value) {
        if (values[index] === value) return;
        const next = values.slice();
        next[index] = value;
        values = next;
        edited(next.join(","), index === 0);
    }
    function preset(index) {
        const preset = timing.presets[index];
        values = [values[0], preset[0] + "ms", ...preset.slice(1), values[5]];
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
        legacyFrames: root.legacyBuffer ? root.values[1] / 1000 : 0
        bufferMs: root.legacyBuffer ? Math.round(root.values[1] / Math.max(1, root.streamFps))
                                    : parseInt(root.values[1], 10)
        targetHundredths: root.values[2]
        historySeconds: root.values[3]
        toleranceUs: root.values[4]
        onPresetPicked: mode => root.preset(mode)
        onBufferEdited: value => root.change(1, value + "ms")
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
