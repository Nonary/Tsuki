import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs as Dialogs
import Streaming.Ui 1.0 as Ui
import QtQuick.Layouts
import "ConsoleStyle.js" as Style
import "ConsoleKeyboardService.js" as Keyboard

ColumnLayout {
    id: form
    objectName: "pluginSourcePane"
    required property var editor
    property alias address: addressField.text
    property bool prerelease: false
    function previewZip(url) {
        editor.previewRelease(url.toString(), prerelease ? "zip-prerelease" : "zip");
    }
    property int choice: 0
    readonly property var selected: reviewing && sourceRow.items ? sourceRow.items[choice] : null
    readonly property bool github: /^https:\/\/github\.com\/[^/]+\/[^/]+(?:\/releases)?\/?$/i.test(address.trim())
    property alias fileControl: fileButton
    property alias channelControl: channelButton
    property alias choiceControl: nextButton
    property alias addressControl: addressField
    property alias advancedControl: advancedButton
    readonly property var sourceRow: editor.screen === "trust" ? editor.review : editor.row
    readonly property bool adding: editor.screen === "address"
    readonly property bool reviewing: editor.screen === "trust"
    spacing: editor.px(12)

    PluginCopy {
        visible: form.adding || form.reviewing
        role: "secondary"
        text: form.adding ? qsTr("Choose a signed plugin ZIP or paste a GitHub repository URL. You can also add an HTTPS catalog.")
                          : form.selected ? qsTr("Check the signing fingerprint with the publisher. New plugins start disabled. Updates keep your current settings.")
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
        placeholderText: "https://github.com/owner/repository"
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
    ConsoleButton {
        id: channelButton
        objectName: "releaseChannel"
        visible: form.adding
        enabled: !form.editor.pendingAction
        text: form.prerelease ? qsTr("GitHub and ZIP · Pre-Release") : qsTr("GitHub and ZIP · Stable")
        onClicked: form.prerelease = !form.prerelease
    }
    ConsoleButton {
        id: fileButton
        objectName: "choosePluginZip"
        visible: form.adding
        enabled: !form.editor.pendingAction
        text: qsTr("Choose ZIP…")
        onClicked: picker.open()
    }
    Dialogs.FileDialog {
        id: picker
        title: qsTr("Choose a signed plugin ZIP")
        nameFilters: [qsTr("Plugin ZIP files (*.zip *.ZIP)")]
        onAccepted: form.previewZip(selectedFile)
    }
    PluginCopy {
        objectName: "reviewedPluginVersion"
        visible: !!form.selected
        text: form.selected ? form.sourceRow.label + "\n" + form.selected.name + "  " + form.selected.version +
              (form.selected.channel === "pre-release" ? qsTr(" · Pre-Release") :
               form.selected.channel === "stable" ? qsTr(" · Stable") : "") + "\n" + form.selected.id : ""
    }
    PluginCopy {
        visible: !!form.selected?.publisher
        text: qsTr("Publisher: %1").arg(form.selected?.publisher || "")
    }
    PluginAccess { plugin: form.selected; objectName: "reviewedPluginAccess" }
    ConsoleButton {
        id: nextButton
        objectName: "releaseNextPlugin"
        visible: !!form.selected && form.sourceRow.items.length > 1
        enabled: !form.editor.pendingAction
        text: qsTr("Next plugin")
        onClicked: form.choice = (form.choice + 1) % form.sourceRow.items.length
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
        visible: !form.adding && (form.editor.advanced || !!form.selected)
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
