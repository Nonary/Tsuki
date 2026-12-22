import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "ConsoleStyle.js" as Style

NavigableDialog {
    id: dialog
    required property var validEndpoint
    signal submitted(string endpoint)
    signal editRequested(Item field)
    title: qsTr("Add PC")
    width: Math.min(Style.px(652, hostWindow), hostWindow.width - 40)
    property bool attempted: false
    readonly property string endpoint: draft.text.trim()
    // The Rust client expects four decimal octets. Reject leading zeroes and
    // give feedback here instead of showing a parse error on the library page.
    function problem(value) {
        const parts = value.split(":");
        const octets = parts[0].split(".");
        if (octets.length !== 4 || !octets.every(n => /^(0|[1-9][0-9]{0,2})$/.test(n) && Number(n) <= 255))
            return qsTr("Enter an IPv4 address, such as 192.168.1.10.");
        if (parts.length > 1 && (parts.length !== 2 || !/^[0-9]{1,5}$/.test(parts[1]) || !Number(parts[1]) || Number(parts[1]) > 65535))
            return qsTr("Use a port between 1 and 65535.");
        return validEndpoint(value) ? "" : qsTr("Check the address and try again.");
    }
    readonly property string error: endpoint || attempted ? problem(endpoint) : ""
    function submit() {
        attempted = true;
        if (error) {
            draft.forceActiveFocus();
            return;
        }
        // The selected host replaces Add PC as the focus target. Let the
        // window resolve its new tile once the ListView has laid it out.
        returnFocus = null;
        fallbackFocus = null;
        close();
        submitted(endpoint);
    }
    onOpened: {
        attempted = false;
        draft.forceActiveFocus();
        draft.selectAll();
    }
    contentItem: ColumnLayout {
        spacing: Style.px(16, dialog.hostWindow)
        ConsoleText {
            Layout.fillWidth: true
            text: qsTr("Enter your gaming PC’s IPv4 address. Include the port if your host uses a custom one.")
            role: "secondary"
            wrapMode: Text.Wrap
        }
        TextField {
            id: draft
            objectName: "addressField"
            property bool addressInput: true
            Layout.fillWidth: true
            Layout.preferredHeight: Style.px(60, dialog.hostWindow)
            maximumLength: 128
            selectByMouse: true
            inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhPreferNumbers
            placeholderText: "192.168.1.10:47989"
            Accessible.name: qsTr("PC address")
            Accessible.description: addressHelp.text
            leftPadding: Style.px(16, dialog.hostWindow)
            color: TsukiTheme.text; placeholderTextColor: TsukiTheme.caption
            background: InkField {
                focused: draft.activeFocus
                invalid: addressHelp.visible
            }
            Keys.onReturnPressed: {
                if (LauncherNavigation.inputMethod === "controller") dialog.editRequested(draft);
                else dialog.submit();
            }
            Keys.onEnterPressed: dialog.submit()
            Keys.onDownPressed: (connectButton.enabled ? connectButton : cancelButton).forceActiveFocus()
            onTextEdited: dialog.attempted = false
        }
        ConsoleText {
            id: addressHelp
            objectName: "addressError"
            Layout.fillWidth: true
            visible: !!dialog.error && (dialog.attempted || !draft.activeFocus || dialog.endpoint.includes(":") ||
                dialog.endpoint.split(".").some(n => Number(n) > 255))
            text: dialog.error; role: "secondary"; color: TsukiTheme.error
            wrapMode: Text.Wrap
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: Style.px(8, dialog.hostWindow)
            spacing: Style.px(12, dialog.hostWindow)
            Item { Layout.fillWidth: true }
            ConsoleButton {
                id: cancelButton
                text: qsTr("Cancel")
                onClicked: dialog.reject()
                KeyNavigation.up: draft
                KeyNavigation.right: connectButton
            }
            ConsoleButton {
                id: connectButton
                objectName: "connectPc"
                text: qsTr("Connect")
                primary: true
                enabled: !!dialog.endpoint && !dialog.error
                onClicked: dialog.submit()
                KeyNavigation.up: draft
            }
        }
    }
}
