import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs as Dialogs
import QtQuick.Layouts

NavigableDialog {
    id: review
    required property var preferences
    property string bindingId
    property url resource
    property url translator
    property string token
    property bool failed: false
    objectName: "shaderReview"
    title: token ? qsTr("Share shader files?") : qsTr("Couldn’t change shader access")
    width: Math.min(620, overlayItem ? overlayItem.width - 32 : 620)
    standardButtons: token ? Dialog.Cancel | Dialog.Ok : Dialog.Close
    function choose(id) {
        bindingId = id;
        shaderFile.open();
    }
    function showError() {
        token = "";
        if (!visible) open();
    }
    function preview(id, data, helper) {
        token = preferences.prepareDrawResources(id, data, helper);
        if (!token) {
            showError();
            return;
        }
        bindingId = id;
        resource = data;
        translator = helper;
        if (!visible) open();
    }
    function forget() {
        if (!preferences.forgetDrawResources()) showError();
    }
    onAccepted: failed = !!token && !preferences.saveDrawResources(token)
    onClosed: {
        preferences.cancelDrawResources();
        resource = "";
        translator = "";
        token = bindingId = "";
        if (failed) Qt.callLater(showError);
        failed = false;
    }
    contentItem: ScrollView {
        implicitHeight: Math.min(body.implicitHeight, Math.max(80, (review.overlayItem?.height || 540) - 240))
        contentWidth: availableWidth
        clip: true
        ColumnLayout {
            id: body
            width: parent.width
            PluginCopy {
                visible: !review.token
                text: qsTr("Check the GPU selection and file permissions. Choose local files that haven’t changed since you selected them.")
            }
            PluginCopy {
                visible: !!review.token
                text: qsTr("On the next stream this sandboxed effect can read the entire selected file. Choose only files you trust.")
                    + "\n\n" + review.bindingId + "\n" + review.resource
            }
            PluginCopy {
                visible: !!review.token && Qt.platform.os === "linux"
                text: review.translator.toString()
                    ? qsTr("This translator will run in the same sandbox.") + "\n" + review.translator
                    : qsTr("The effect uses the system shader translator if installed.")
            }
            ConsoleButton {
                visible: !!review.token && Qt.platform.os === "linux"
                text: review.translator.toString() ? qsTr("Use system translator") : qsTr("Choose translator")
                onClicked: {
                    if (review.translator.toString()) review.preview(review.bindingId, review.resource, "");
                    else translatorFile.open();
                }
            }
            PluginCopy {
                visible: !!review.token
                text: qsTr("This replaces any previous selection. Choose the files again after changing them or updating the effect.")
            }
        }
    }
    property Dialogs.FileDialog shaderFile: Dialogs.FileDialog {
        title: qsTr("Choose a shader library")
        nameFilters: [qsTr("Shader libraries (*.dll *.DLL)")]
        onAccepted: review.preview(review.bindingId, selectedFile, "")
    }
    property Dialogs.FileDialog translatorFile: Dialogs.FileDialog {
        title: qsTr("Choose a shader translator")
        nameFilters: [qsTr("Shared libraries (*.so *.so.*)")]
        onAccepted: review.preview(review.bindingId, review.resource, selectedFile)
    }
}
