import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "ConsoleKeyboardService.js" as Keyboard

// One-shot launcher intent. Nothing here grants host authority; the existing
// bridge and session owner still authenticate and validate each request.
Item {
    id: cli
    required property var request
    required property var endpointValidator
    readonly property bool active: !!request.command
    readonly property bool searching: phase === "search"
    property string phase: "initial"
    property bool scanComplete: false
    property string result: ""
    property int resultCode: 1
    signal hostChosen(string command, string endpoint)
    signal gameChosen(string appId)
    signal quitChosen(string appId)
    signal finished(int code)

    function begin(saved) {
        if (!active || phase !== "initial")
            return;
        if (request.endpoint) {
            choose(request.endpoint);
            return;
        }
        phase = "search";
        for (let ep in saved)
            candidate(ep, saved[ep]);
        dialog.open();
    }
    function candidate(endpoint, name) {
        if (!searching || !endpointValidator(endpoint))
            return;
        const hasName = !!name && name !== endpoint;
        const label = hasName ? name.replace(/[<>]/g, "") + " · " + endpoint : endpoint;
        for (let i = 0; i < hosts.count; ++i) {
            const row = hosts.get(i);
            if (row.endpoint !== endpoint) continue;
            if (row.label === endpoint && hasName) hosts.setProperty(i, "label", label);
            return;
        }
        hosts.append({endpoint: endpoint, label: label});
    }
    function choose(endpoint) {
        if (phase !== "initial" && !searching)
            return;
        if (!endpointValidator(endpoint)) {
            showResult(false, qsTr("Enter a valid IPv4 address and optional port."));
            return;
        }
        phase = request.command === "pair" ? "pair" : "library";
        if (phase === "pair")
            dialog.close();
        else
            dialog.open();
        hostChosen(request.command, endpoint);
    }
    function libraryFinished(ok, idle, games, message, quitAppId = "") {
        if (phase !== "library")
            return;
        if (!ok) {
            showResult(false, message || qsTr("Could not load the authenticated library."));
            return;
        }
        const running = games.find(game => game.running);
        if (request.command === "quit") {
            const target = quitAppId ? games.find(game => game.appid === quitAppId) : running;
            if (!target) {
                showResult(false, qsTr("The host does not report a running app. No quit request was sent."));
                return;
            }
            phase = "quit";
            dialog.close();
            quitChosen(target.appid);
            return;
        }
        let selector = request.selector;
        let byId = /^[0-9]+$/.test(selector);
        let matches = games.filter(game => byId ? game.appid === selector : game.name === selector);
        if (matches.length !== 1) {
            showResult(false, matches.length ? qsTr("More than one app has that title. Use the app ID from list-apps.") : qsTr("No app matches the requested ID or exact title."));
            return;
        }
        if (!idle && (!running || running.appid !== matches[0].appid)) {
            if (running)
                showResult(false, qsTr("%1 is running. Quit it separately before starting another app.").arg(running.name));
            else
                showResult(false, qsTr("The host does not report an idle session. No app was started."));
            return;
        }
        phase = "stream";
        dialog.close();
        gameChosen(matches[0].appid);
    }
    function viewerFinished(ok, connected, message) {
        if (phase !== "stream")
            return;
        if (ok && connected) {
            phase = "done";
            finished(0);
        } else {
            showResult(false, ok ? qsTr("Playback stopped before connecting.") : (message || qsTr("Playback failed.")));
        }
    }
    function showResult(ok, message) {
        phase = "result";
        resultCode = ok ? 0 : 1;
        result = message;
        dialog.open();
        Qt.callLater(closeButton.forceActiveFocus);
    }
    function dismiss() {
        if (phase !== "search" && phase !== "result")
            return;
        let code = phase === "result" ? resultCode : 1;
        phase = "done";
        finished(code);
    }

    ListModel { id: hosts }
    NavigableDialog {
        id: dialog
        width: Math.min(640, cli.width - 40)
        title: cli.searching ? qsTr("Choose a PC") : cli.phase === "library" ? qsTr("Loading games…") : qsTr("Command result")
        closePolicy: cli.phase === "library" ? Popup.NoAutoClose : Popup.CloseOnEscape
        onRejected: cli.dismiss()
        onOpened: (cli.searching ? hostAddress : closeButton).forceActiveFocus()
        contentItem: ColumnLayout {
            ConsoleText {
                visible: cli.searching
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: !cli.scanComplete ? qsTr("Searching the local network…") : hosts.count ? qsTr("Select a saved or discovered address, or enter one below.") : qsTr("No PCs found. Enter an address to continue.")
            }
            LauncherComboBox {
                objectName: "cliHosts"
                visible: cli.searching && hosts.count > 0
                Layout.fillWidth: true
                model: hosts
                textRole: "label"
                currentIndex: -1
                onActivated: index => hostAddress.text = hosts.get(index).endpoint
            }
            TextField {
                id: hostAddress
                background: InkField { focused: hostAddress.activeFocus }
                property bool addressInput: true
                visible: cli.searching
                Layout.fillWidth: true
                placeholderText: qsTr("IPv4 address[:port]")
                Keys.onReturnPressed: function (event) {
                    if (LauncherNavigation.inputMethod === "controller")
                        Keyboard.openFor(hostAddress, dialog.hostWindow, true, null);
                    else
                        event.accepted = false;
                }
                onAccepted: if (chooseButton.enabled) chooseButton.clicked()
            }
            ConsoleButton {
                id: chooseButton
                objectName: "cliChooseHost"
                text: qsTr("Continue")
                visible: cli.searching
                enabled: visible && cli.endpointValidator(hostAddress.text.trim())
                onClicked: cli.choose(hostAddress.text.trim())
            }
            GameProgressSpinner {
                Layout.alignment: Qt.AlignHCenter
                visible: cli.phase === "library"
                running: visible
            }
            ConsoleText {
                visible: cli.phase === "result"
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                textFormat: Text.PlainText
                text: cli.result
            }
            ConsoleButton {
                id: closeButton
                visible: cli.searching || cli.phase === "result"
                text: cli.searching ? qsTr("Cancel") : qsTr("Close")
                onClicked: cli.dismiss()
            }
        }
    }
}
