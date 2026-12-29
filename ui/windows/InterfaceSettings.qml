import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Streaming.Ui 1.0 as Ui

ColumnLayout {
    id: root
    property var settingsNavigation: null
    spacing: 0
    required property var preferences
    property bool reducedMotion: false
    readonly property var rows: [motion, language, mode, controller, fullscreenAction]
    readonly property bool editing: language.popup.visible || mode.popup.visible
    signal motionChangedByUser(bool reduced)
    signal modeChosen(string mode)
    property bool fullscreen: false
    signal toggleFullscreen()

    ConsoleCheckBox {
        settingsNavigation: root.settingsNavigation
        id: motion
        Layout.fillWidth: true
        text: qsTr("Reduce interface motion")
        checked: root.reducedMotion
        onToggled: root.motionChangedByUser(checked)
        Keys.onReturnPressed: activateSetting()
    }
    ConsoleSettingRow {
        settingsNavigation: root.settingsNavigation
        Layout.fillWidth: true
        editorFocusStop: true
        labelItem: ConsoleText { text: qsTr("Language") }
        editor: AutoResizingComboBox {
            id: language
            objectName: "launcherLanguage"
            model: [{key: "auto", label: qsTr("Automatic")}].concat(Array.from(root.preferences.languages))
            textRole: "label"
            valueRole: "key"
            function savedIndex() { return model.findIndex(item => item.key === root.preferences.language); }
            currentIndex: savedIndex()
            onActivated: {
                root.preferences.language = currentValue;
                currentIndex = Qt.binding(savedIndex);
            }
            onModelChanged: Qt.callLater(recalculateWidth)
        }
    }
    ConsoleSettingRow {
        settingsNavigation: root.settingsNavigation
        Layout.fillWidth: true
        editorFocusStop: true
        labelItem: ConsoleText { text: qsTr("GUI display mode") }
        editor: AutoResizingComboBox {
            id: mode
            objectName: "launcherDisplayMode"
            model: [{key: "windowed", label: qsTr("Windowed")},
                {key: "maximized", label: qsTr("Maximized")},
                {key: "fullscreen", label: qsTr("Fullscreen")}]
            textRole: "label"
            valueRole: "key"
            function savedIndex() { return model.findIndex(item => item.key === root.preferences.displayMode); }
            currentIndex: savedIndex()
            onActivated: {
                root.modeChosen(currentValue);
                currentIndex = Qt.binding(savedIndex);
            }
            onModelChanged: Qt.callLater(recalculateWidth)
        }
    }
    ConsoleCheckBox {
        settingsNavigation: root.settingsNavigation
        id: controller
        Layout.fillWidth: true
        text: qsTr("Fullscreen with a controller")
        description: qsTr("Enter fullscreen when a controller is connected, and stay there until you choose Exit fullscreen or press F11. Mouse and keyboard use do not change the window mode.")
        checked: root.preferences.controllerFullscreen
        onToggled: root.preferences.controllerFullscreen = checked
        Keys.onReturnPressed: activateSetting()
    }
    SettingsAction {
        settingsNavigation: root.settingsNavigation
        id: fullscreenAction
        text: root.fullscreen ? qsTr("Exit fullscreen") : qsTr("Enter fullscreen")
        ToolTip.text: qsTr("Temporarily switch the launcher display mode (F11).")
        onClicked: root.toggleFullscreen()
    }
}
