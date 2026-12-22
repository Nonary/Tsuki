import QtQuick
import QtQuick.Controls
import Moonlight.Ui 1.0 as Ui
import QtQuick.Layouts
import "ConsoleStyle.js" as Style
import "ConsoleKeyboardService.js" as Keyboard

ColumnLayout {
    id: form
    required property var editor
    property alias address: addressField.text
    property alias addressControl: addressField
    property alias advancedControl: advancedButton
    readonly property var sourceRow: editor.screen === "trust" ? editor.review : editor.row
    readonly property bool adding: editor.screen === "address"
    readonly property bool reviewing: editor.screen === "trust"
    spacing: editor.px(12)

    PluginCopy {
        visible: form.adding || form.reviewing
        role: "secondary"
        text: form.adding ? qsTr("Enter the HTTPS address provided by the collection owner. You’ll review the source before adding it.")
                          : qsTr("Add this source only if you recognize the address and trust its owner. Nothing will be installed automatically.")
    }
    PluginCopy { visible: form.adding; role: "caption"; text: qsTr("Repository address") }
    Ui.TextField {
        theme: TsukiTheme
        id: addressField
        objectName: "repoAddress"
        Layout.fillWidth: true
        visible: form.adding
        enabled: !form.editor.pendingAction
        Accessible.name: qsTr("Repository address")
        selectByMouse: true; maximumLength: 2048
        placeholderText: "https://example.org/collection"
        inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
        font.family: TsukiTheme.face; font.pixelSize: Style.typeSize("body", form.editor.hostWindow)
        implicitHeight: form.editor.px(50)
        leftPadding: form.editor.px(12); rightPadding: leftPadding
        color: TsukiTheme.text; placeholderTextColor: TsukiTheme.caption
        function activate() {
            if (LauncherNavigation.inputMethod === "controller")
                Keyboard.openFor(addressField, form.editor.hostWindow, false);
            else form.editor.requestPreview();
        }
        Keys.onReturnPressed: activate()
        Keys.onEnterPressed: activate()
        Keys.onDownPressed: form.editor.stepFocus(1)
        Keys.onUpPressed: form.editor.stepFocus(-1)
        onTextEdited: form.editor.feedback = ""
    }
    Washi {
        visible: !form.adding
        Layout.fillWidth: true
        implicitHeight: addressBlock.implicitHeight + 2 * form.editor.px(12)
        ColumnLayout {
            id: addressBlock
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: form.editor.px(14) }
            spacing: form.editor.px(4)
            PluginCopy {
                role: "caption"
                text: form.sourceRow.official ? qsTr("Built-in source") : qsTr("Repository address")
            }
            PluginCopy {
                objectName: "reviewedRepoAddress"
                text: form.sourceRow.address || ""
                wrapMode: Text.WrapAnywhere
            }
        }
    }
    PluginCopy {
        visible: !form.adding && !!text
        role: "secondary"; text: form.sourceRow.description || ""
    }
    PluginCopy {
        visible: !form.adding && form.sourceRow.pluginCount !== undefined
        role: "caption"; text: qsTr("Plugins in this collection: %1").arg(form.sourceRow.pluginCount ?? 0)
    }
    ConsoleButton {
        id: advancedButton
        visible: !form.adding
        objectName: "repoAdvanced"
        textOnly: true
        text: form.editor.advanced ? qsTr("Hide technical details") : qsTr("Technical details")
        onClicked: form.editor.toggleAdvanced()
    }
    PluginCopy {
        id: fingerprint
        objectName: "repoFingerprint"
        visible: !form.adding && form.editor.advanced
        role: "secondary"
        text: qsTr("Signing fingerprint\n%1").arg(form.sourceRow.fingerprint || qsTr("Not available"))
    }
    PluginCopy {
        visible: fingerprint.visible
        role: "caption"
        text: form.reviewing ? qsTr("For another identity check, compare this fingerprint with one obtained independently from the source owner.")
                             : qsTr("Updates must be authorized by the trusted source.")
    }
}
