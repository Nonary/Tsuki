import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// This standalone host view has no launcher scene, backend or plugin objects.
ApplicationWindow {
    required property var launcherPreferences
    id: recovery
    title: qsTr("Tsuki · Diagnostics")
    visible: true
    width: 540
    height: minimumHeight
    minimumWidth: 440
    minimumHeight: panel.implicitHeight + 64
    color: "#10151b"
    palette.windowText: "#f4f5f8"
    palette.text: "#f4f5f8"
    palette.buttonText: "#f4f5f8"
    palette.button: "#334257"

    ColumnLayout {
        id: panel
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 32 }
        spacing: 18
        Label {
            text: qsTr("Launcher unavailable")
            font.pixelSize: 24
            font.bold: true
        }
        Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: recovery.launcherPreferences.activeCoreSandbox
                ? qsTr("Tsuki could not start its isolated launcher. Check that your package includes the matching backend and that your system supports SDK workers. No native launcher was loaded.")
                : qsTr("Tsuki could not load the native launcher. Check your installation or restore plugin isolation.")
        }
        CheckBox {
            objectName: "sandboxCorePluginsToggle"
            text: qsTr("Sandbox core plugins")
            checked: recovery.launcherPreferences.sandboxCorePlugins
            onToggled: recovery.launcherPreferences.sandboxCorePlugins = checked
        }
        Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: qsTr("Turning this off gives core plugins full access to the client and your files. Only use native mode with a trusted package. Restart Tsuki to apply changes.")
        }
        Button {
            text: qsTr("Close")
            Layout.alignment: Qt.AlignRight
            focus: true
            onClicked: recovery.close()
        }
    }
}
