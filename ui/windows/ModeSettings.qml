import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "ConsoleKeyboardService.js" as Keyboard

ColumnLayout {
    id: root
    property var settingsNavigation: null
    spacing: 0
    property int streamWidth: 1280
    property int streamHeight: 720
    property bool belowRefresh: false
    property int savedFps: 60
    property string fpsPreset: "fixed" // maximum follows the display; custom never does
    property var refreshRates: []
    readonly property int maximum: refreshRates.length ? Math.max(...refreshRates) : 0
    function protectedRate(hz) { return Math.floor(hz * (3600 - hz) / 3600); }
    readonly property int maximumPreset: belowRefresh && validRate(protectedRate(maximum)) ? protectedRate(maximum) : maximum
    readonly property int fps: fpsPreset === "maximum" && maximumPreset ? maximumPreset : savedFps
    property var screens: Qt.application.screens
    readonly property int pixelLimit: 3840 * 2160
    property alias resolutionRow: sizes
    property alias rateRow: rates
    readonly property bool customEditorOpen: editor.visible
    signal committed
    function validSize(w, h) {
        return Number.isInteger(w) && Number.isInteger(h) && Math.min(w, h) >= 256 && Math.max(w, h) <= 8192 && w * h <= pixelLimit;
    }
    function validRate(n) {
        return Number.isInteger(n) && n >= 10 && n <= 9999;
    }
    function restore(w, h, n, preset) {
        streamWidth = validSize(w, h) ? w : 1280;
        streamHeight = validSize(w, h) ? h : 720;
        savedFps = validRate(n) ? n : 60;
        // Older profiles only stored a number: infer maximum only for the
        // native preset (or its VRR equivalent when VRR is already on).
        fpsPreset = ["maximum", "fixed", "custom"].includes(preset) ? preset :
            savedFps === maximum || savedFps === maximumPreset ? "maximum" :
            presetRates().includes(savedFps) ? "fixed" : "custom";
    }
    function resolutions() {
        let rows = [], add = (w, h, label) => {
            if (!validSize(w, h))
                return;
            let row = rows.find(r => r.w === w && r.h === h);
            if (row)
                row.label += " · " + label;
            else
                rows.push({
                    w: w,
                    h: h,
                    label: label
                });
        };
        for (let p of [[1280, 720, "720p"], [1920, 1080, "1080p"], [2560, 1440, "1440p"], [3840, 2160, "4K"]])
            add(...p);
        for (let screen of screens) {
            let w = Math.round(screen.width * screen.devicePixelRatio), h = Math.round(screen.height * screen.devicePixelRatio);
            if (!rows.some(r => r.w === w && r.h === h && r.native)) {
                add(w, h, qsTr("Native %1 × %2").arg(w).arg(h));
                let row = rows.find(r => r.w === w && r.h === h);
                if (row)
                    row.native = true;
            }
        }
        if (!rows.some(r => r.w === streamWidth && r.h === streamHeight))
            add(streamWidth, streamHeight, qsTr("Custom %1 × %2").arg(streamWidth).arg(streamHeight));
        return rows.sort((a, b) => a.w * a.h - b.w * b.h).concat([
            {
                w: 0,
                h: 0,
                label: qsTr("Custom…")
            }
        ]);
    }
    function presetRates() {
        const items = [30, 60, ...refreshRates, ...refreshRates.map(protectedRate)];
        return [...new Set(items)].filter(n => validRate(n) && !(maximumPreset !== maximum && n === maximum));
    }
    function frameRates() {
        const rows = presetRates().map(n => ({n, custom: false, label: qsTr("%1 FPS").arg(n)}));
        if (fpsPreset === "custom" || !rows.some(r => r.n === fps))
            rows.push({n: fps, custom: fpsPreset === "custom", label: qsTr("Custom %1 FPS").arg(fps)});
        return rows.sort((a, b) => a.n - b.n).concat([{n: 0, label: qsTr("Custom…")}]);
    }
    function selectedRate(row) { return row.n === fps && row.custom === (fpsPreset === "custom"); }
    function selectRate(n, custom) {
        savedFps = n;
        fpsPreset = custom ? "custom" : n === maximumPreset ? "maximum" : "fixed";
    }
    ConsoleSettingRow {
        settingsNavigation: root.settingsNavigation
        Layout.fillWidth: true
        editorFocusStop: true
        description: qsTr("Choose the image size requested from the host.") + "\n\n" + qsTr("Setting values too high for your PC or network connection may cause lag, stuttering, or errors.")
        labelItem: ConsoleText { text: qsTr("Resolution") }
        editor: AutoResizingComboBox {
            id: sizes
            textRole: "label"
            model: root.resolutions()
            displayText: model.find(r => r.w === root.streamWidth && r.h === root.streamHeight)?.label || ""
            currentIndex: model.findIndex(r => r.w === root.streamWidth && r.h === root.streamHeight)
            popup.onAboutToShow: currentIndex = model.findIndex(r => r.w === root.streamWidth && r.h === root.streamHeight)
            onActivated: i => {
                // Changing width rebuilds the model. Snapshot both dimensions
                // before the selected index can refer to a different row.
                const { w, h } = model[i];
                if (w) {
                    root.streamWidth = w;
                    root.streamHeight = h;
                    root.committed();
                } else
                    editor.edit(true);
            }
        }
    }
    ConsoleSettingRow {
        settingsNavigation: root.settingsNavigation
        Layout.fillWidth: true
        editorFocusStop: true
        description: qsTr("Choose how many frames per second the host should send.")
        labelItem: ConsoleText { text: qsTr("Frame rate") }
        editor: AutoResizingComboBox {
            id: rates
            textRole: "label"
            model: root.frameRates()
            displayText: model.find(root.selectedRate)?.label || ""
            currentIndex: model.findIndex(root.selectedRate)
            popup.onAboutToShow: currentIndex = model.findIndex(root.selectedRate)
            onActivated: i => {
                let row = model[i];
                if (row.n) {
                    root.selectRate(row.n, row.custom);
                    root.committed();
                } else
                    editor.edit(false);
            }
        }
    }
    NavigableDialog {
        id: editor
        objectName: "modeEditor"
        width: Math.min(520, hostWindow ? hostWindow.width - 40 : 520)
        property bool sizeMode: true
        title: sizeMode ? qsTr("Custom resolution") : qsTr("Custom frame rate")
        standardButtons: Dialog.Cancel
        function edit(size) {
            sizeMode = size;
            first.text = String(size ? root.streamWidth : root.fps);
            second.text = String(root.streamHeight);
            open();
        }
        onOpened: first.forceActiveFocus()
        contentItem: ColumnLayout {
            ConsoleText {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: editor.sizeMode ? qsTr("Enter width × height (256–8192 each, up to 4K pixels). The host may need a manual resolution.") : qsTr("Enter a requested frame rate from 10 to 9999 FPS.")
            }
            TextField {
                id: first
                background: InkField { focused: first.activeFocus }
                objectName: "modeFirst"
                Layout.fillWidth: true
                inputMethodHints: Qt.ImhDigitsOnly
                validator: IntValidator {
                    bottom: editor.sizeMode ? 256 : 10
                    top: editor.sizeMode ? 8192 : 9999
                }
                Keys.onReturnPressed: if (LauncherNavigation.inputMethod === "controller")
                    Keyboard.openFor(first, editor.hostWindow, true, null)
                else
                    done.forceActiveFocus()
            }
            TextField {
                id: second
                background: InkField { focused: second.activeFocus }
                visible: editor.sizeMode
                Layout.fillWidth: true
                inputMethodHints: Qt.ImhDigitsOnly
                validator: IntValidator {
                    bottom: 256
                    top: 8192
                }
                Keys.onReturnPressed: if (LauncherNavigation.inputMethod === "controller")
                    Keyboard.openFor(second, editor.hostWindow, true, null)
                else
                    done.forceActiveFocus()
            }
            ConsoleButton {
                id: done
                objectName: "modeDone"
                text: qsTr("Done")
                enabled: first.acceptableInput && (!editor.sizeMode || (second.acceptableInput && root.validSize(Number(first.text), Number(second.text))))
                onClicked: {
                    if (editor.sizeMode) {
                        root.streamWidth = Number(first.text);
                        root.streamHeight = Number(second.text);
                    } else
                        root.selectRate(Number(first.text), true);
                    editor.accept();
                    root.committed();
                }
            }
        }
    }
}
