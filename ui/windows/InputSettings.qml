import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id: root
    property var settingsNavigation: null
    spacing: 0
    property bool absolute: false
    property int grab: 0
    property bool trackpad: false
    property bool swapMouse: false
    property bool reverse: false
    property bool swapPad: false
    property bool forcePad: true
    property bool background: false
    property bool padMouse: true
    readonly property var rows: [mouse, shortcuts, touch, buttons, wheel, swap, force, hold, bg]
    readonly property string desktop: [absolute, swapMouse, reverse, grab, trackpad].map(Number).join(",")
    readonly property string pad: [swapPad, forcePad, background, padMouse].map(Number).join(",")
    readonly property bool editing: shortcuts.popup.visible
    signal edited
    function restore(p) {
        absolute = p.absolute === true;
        grab = [0, 1, 2].includes(p.grab) ? p.grab : 0;
        trackpad = p.trackpad === true;
        swapMouse = p.swapMouse === true;
        reverse = p.reverse === true;
        swapPad = p.swapPad === true;
        forcePad = p.forcePad !== false;
        background = p.background === true;
        padMouse = p.padMouse !== false;
    }
    function snapshot() {
        return {
            absolute,
            grab,
            trackpad,
            swapMouse,
            reverse,
            swapPad,
            forcePad,
            background,
            padMouse
        };
    }
    ConsoleText {
        leftPadding: 12; bottomPadding: 8; role: "heading"
        text: qsTr("Mouse & keyboard")
    }
    ConsoleCheckBox {
        settingsNavigation: root.settingsNavigation
        id: mouse
        Layout.fillWidth: true
        text: qsTr("Optimize mouse for remote desktop instead of games")
        description: qsTr("This enables seamless mouse control without capturing the client's mouse cursor. It is ideal for remote desktop usage but will not work in most games.")
        checked: root.absolute
        onToggled: {
            root.absolute = checked;
            root.edited();
        }
    }
    ConsoleSettingRow {
        settingsNavigation: root.settingsNavigation
        Layout.fillWidth: true
        editorFocusStop: true
        labelItem: ConsoleText { text: qsTr("Capture system keyboard shortcuts") }
        editor: AutoResizingComboBox {
            id: shortcuts
            model: [qsTr("Off"), qsTr("In fullscreen"), qsTr("Always")]
            currentIndex: root.grab
            onActivated: {
                root.grab = currentIndex;
                root.edited();
            }
        }
    }
    ConsoleCheckBox {
        settingsNavigation: root.settingsNavigation
        id: touch
        Layout.fillWidth: true
        text: qsTr("Use touchscreen as a virtual trackpad")
        description: qsTr("When checked, the touchscreen acts like a trackpad. When unchecked, the touchscreen will directly control the mouse pointer.")
        checked: root.trackpad
        onToggled: {
            root.trackpad = checked;
            root.edited();
        }
    }
    ConsoleCheckBox {
        settingsNavigation: root.settingsNavigation
        id: buttons
        Layout.fillWidth: true
        text: qsTr("Swap left and right mouse buttons")
        checked: root.swapMouse
        onToggled: {
            root.swapMouse = checked;
            root.edited();
        }
    }
    ConsoleCheckBox {
        settingsNavigation: root.settingsNavigation
        id: wheel
        Layout.fillWidth: true
        text: qsTr("Reverse mouse scrolling direction")
        checked: root.reverse
        onToggled: {
            root.reverse = checked;
            root.edited();
        }
    }
    ConsoleText {
        leftPadding: 12; topPadding: 20; bottomPadding: 8; role: "heading"
        text: qsTr("Controllers")
    }
    ConsoleCheckBox {
        settingsNavigation: root.settingsNavigation
        id: swap
        Layout.fillWidth: true
        text: qsTr("Swap A/B and X/Y")
        description: qsTr("This switches gamepads into a Nintendo-style button layout")
        checked: root.swapPad
        onToggled: {
            root.swapPad = checked;
            root.edited();
        }
    }
    ConsoleCheckBox {
        settingsNavigation: root.settingsNavigation
        id: force
        objectName: "forcePlayerOne"
        Layout.fillWidth: true
        text: qsTr("Force gamepad #1 always connected")
        description: qsTr("Keeps a gamepad connected on the host even if no controller is attached. A PlayStation or Nintendo controller connected before the stream starts uses its own family instead.")
        checked: root.forcePad
        onToggled: {
            root.forcePad = checked;
            root.edited();
        }
    }
    ConsoleCheckBox {
        settingsNavigation: root.settingsNavigation
        id: hold
        Layout.fillWidth: true
        text: qsTr("Enable mouse control with gamepads by holding Start")
        checked: root.padMouse
        onToggled: {
            root.padMouse = checked;
            root.edited();
        }
    }
    ConsoleCheckBox {
        settingsNavigation: root.settingsNavigation
        id: bg
        Layout.fillWidth: true
        text: qsTr("Process gamepad input in background")
        description: qsTr("Send gamepad input to the host while Tsuki is in the background.")
        checked: root.background
        onToggled: {
            root.background = checked;
            root.edited();
        }
    }
}
