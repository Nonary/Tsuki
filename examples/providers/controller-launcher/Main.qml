import QtQuick

// No native sidecar, device access, file storage or plugin dependencies.
// The launcher retains the policy, controls and presentation for this demo.
Window {
    id: root
    required property var cliRequest
    required property var launcherPreferences
    required property var launcherUpdates
    property bool sessionOwnsInput: false
    property bool gamepadConnected: false
    width: 1120
    height: 700
    visible: true
    color: "#111923"
    title: qsTr("Controller launcher")

    readonly property var actions: backend.actions
    readonly property var hosts: backend.savedPcs()
    readonly property var endpoints: Object.keys(hosts)
    property int pc: Math.max(0, endpoints.indexOf(backend.savedHost()))
    readonly property string ep: endpoints[pc] || ""
    property var library: []
    property int gameIndex: 0
    readonly property var game: library[gameIndex] || null
    property var pads: []
    property bool refreshing: false
    property var profile: backend.videoProfile(ep)
    property var overrides: ({})
    readonly property var effective: Object.assign({}, profile, overrides.video || {})
    property int selection: 0
    onSelectionChanged: if (selection < 8) refreshing = false
    property string status: ep ? qsTr("Choose an action.") : qsTr("Pair a computer with the built-in launcher first.")
    property string running: ""
    readonly property bool pending: actions.busy || running !== ""
    readonly property var labels: [
        qsTr("Open library"), qsTr("Next computer"),
        qsTr("Save PC preset · 60 FPS"), Object.keys(overrides).length ? qsTr("Use PC settings") : qsTr("Set game to 90 FPS"),
        qsTr("Next game"), game && game.running ? qsTr("Resume game") : qsTr("Start game"),
        qsTr("Wake computer"), qsTr("Test network"),
        qsTr("Refresh controllers"), qsTr("Move first to last"),
        pads[0]?.visible ? qsTr("Hide first controller") : qsTr("Show first controller"),
        pads[0]?.telemetry ? qsTr("Stop sharing sensors") : qsTr("Share sensors")
    ]
    function allowed(n) {
        if (n === 8) return true;
        if (n === 9) return pads.length > 1;
        if (n === 10) return pads.length > 0;
        if (n === 11) return pads.length && pads[0].visible && pads[0].telemetryAvailable;
        if (n === 1) return endpoints.length > 1;
        if (n === 3 || n === 5) return !!game;
        if (n === 4) return library.length > 1;
        if (n === 6) {
            const info = backend.lastInfo(ep);
            return !!(info.canWake || info.mac);
        }
        return !!ep;
    }
    function start(cmd, args) {
        running = cmd;
        if (backend.run(cmd, ep, args)) return true;
        running = "";
        return false;
    }
    function launch() {
        // Game overrides are checked and applied by the app before playback.
        const p = profile;
        const mode = [p.width || 1280, p.height || 720, p.fps || 60].join("x");
        const args = [game.appid, game.running ? "--resume" : "--launch", "--mode=" + mode,
                      "--bitrate=" + (p.kbps || 10000), "--channels=" + (p.channels || 2)];
        if (p.codec) args.push("--profile=" + p.codec + (p.hdr ? "-hdr" : ""));
        return start("stream", args);
    }
    function activate(n) {
        if (pending || !allowed(n)) return;
        status = qsTr("Waiting for the application…");
        let queued = false;
        if (n === 0) queued = start("ui-library-v3", []);
        if (n === 1) {
            pc = (pc + 1) % endpoints.length;
            library = [];
            overrides = {};
            profile = backend.videoProfile(ep);
            status = qsTr("Computer selected.");
            return;
        }
        if (n === 2) queued = actions.saveStream(ep, "", {video: {
            width: 1920, height: 1080, fps: 60, fpsPreset: "fixed", kbps: 20000, channels: 2
        }});
        if (n === 3) queued = Object.keys(overrides).length
            ? actions.clearGame(ep, game.appid)
            : actions.saveStream(ep, game.appid, {video: {fps: 90, fpsPreset: "fixed"}});
        if (n === 4) {
            gameIndex = (gameIndex + 1) % library.length;
            overrides = {};
            queued = actions.loadStream(ep, game.appid);
        }
        if (n === 5) queued = launch();
        if (n === 6) queued = actions.wakePc(ep);
        if (n === 7) queued = start("test-network", []);
        if (n === 8) {
            refreshing = false;
            pads = [];
            queued = actions.requestControllers();
        }
        if (n >= 9) {
            const rows = pads.map(p => ({id: p.id, visible: p.visible, telemetry: p.telemetry}));
            if (n === 9) rows.push(rows.shift());
            if (n === 10) {
                rows[0].visible = !rows[0].visible;
                if (!rows[0].visible) rows[0].telemetry = false;
            }
            if (n === 11) rows[0].telemetry = !rows[0].telemetry;
            queued = actions.saveControllers(rows);
        }
        if (!queued) status = qsTr("Request unavailable.");
    }
    // One approved snapshot gives one invalidation, with no device details.
    // Ask for a new list only while the controller section is in use.
    Timer {
        interval: 350
        running: root.refreshing && root.visible && root.active && !root.pending
        onTriggered: root.activate(8)
    }
    Connections {
        target: root.actions
        ignoreUnknownSignals: true
        function onControllersChanged() {
            root.pads = [];
            root.refreshing = root.selection >= 8;
            root.status = qsTr("Controllers changed. Refresh requires approval.");
        }
        function onFinished(action, ok, value) {
            if (value.controllers) root.pads = value.controllers;
            if (value.profile && value.ep === root.ep) root.profile = value.profile.video;
            if (root.game && value.app === root.game.appid) root.overrides = value.overrides || {};
            if (ok && action === "wake") root.status = qsTr("Wake packet sent.");
            else if (action === "saveControllers" && !ok) {
                root.pads = [];
                root.status = qsTr("No change confirmed. Refresh controllers.");
            } else root.status = ok ? qsTr("Ready.") : qsTr("Request declined or no longer available.");
        }
    }
    Connections {
        target: backend
        function onMessage(text) { root.status = text; }
        function onSnapshot(name, games, selected) {
            root.library = games;
            root.gameIndex = Math.max(0, games.findIndex(g => g.appid === selected));
            root.overrides = {};
        }
        function onDone(ok) {
            const command = root.running;
            root.running = "";
            if (ok && command === "ui-library-v3" && root.game)
                root.actions.loadStream(root.ep, root.game.appid);
            else if (command !== "test-network")
                root.status = ok ? qsTr("Ready.") : qsTr("Request did not complete.");
        }
    }
    function markPhysicalInput(method) {}
    function smokeShelf() { return !!root.actions && root.actions.version === 1 && labels.length === 12; }
    function routePadButton(family, button) {
        if (button === "south") activate(selection);
        if (button === "up" || button === "down") selection = (selection + (button === "up" ? 10 : 2)) % 12;
        if (button === "left" || button === "right") selection ^= 1;
        if (button === "north") { selection = 8; activate(8); }
        return 0;
    }

    Item {
        id: card
        focus: true
        anchors.centerIn: parent
        width: 1024
        height: 640
        scale: Math.min(root.width / width, root.height / height)
        Keys.onPressed: event => {
            const key = ({[Qt.Key_Return]: "south", [Qt.Key_Enter]: "south", [Qt.Key_Left]: "left",
                          [Qt.Key_Right]: "right", [Qt.Key_Up]: "up", [Qt.Key_Down]: "down"})[event.key];
            if (event.key === Qt.Key_F5) {
                if (!event.isAutoRepeat) root.routePadButton("keyboard", "north");
                event.accepted = true;
            } else if (key) { root.routePadButton("keyboard", key); event.accepted = true; }
        }
        component Line: Text {
            width: 916
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: "#eff5fa"
            font.pixelSize: 22
        }
        Column {
            x: 54
            y: 28
            spacing: 10
            Line { text: qsTr("CONTROLLER LAUNCHER"); color: "#5fd8ba"; font.pixelSize: 15; font.letterSpacing: 2 }
            Line {
                text: (root.hosts[root.ep] || root.ep || qsTr("No saved computers")) +
                      (root.game ? "    /    " + root.game.name : "")
                font.pixelSize: 32
                font.bold: true
            }
            Line {
                text: (root.effective.width || 1280) + " × " + (root.effective.height || 720) +
                      "    ·    " + (root.effective.fps || 60) + " FPS    ·    " +
                      (root.effective.kbps || 10000) / 1000 + " Mbps"
                color: "#abbcce"
            }
            Grid {
                columns: 2
                spacing: 10
                Repeater {
                    model: root.labels
                    Rectangle {
                        required property int index
                        required property string modelData
                        width: 453
                        height: 49
                        radius: 8
                        color: root.selection === index ? "#284f51" : "#1d2c3d"
                        border.color: root.selection === index ? "#5fd8ba" : "#25374b"
                        border.width: 2
                        Line {
                            anchors.verticalCenter: parent.verticalCenter
                            x: 18
                            width: parent.width - 32
                            text: modelData
                            color: root.allowed(index) ? "#f3f8ff" : "#8393a5"
                            font.pixelSize: 20
                        }
                        MouseArea { anchors.fill: parent; onClicked: { root.selection = index; root.activate(index); } }
                    }
                }
            }
            Line {
                text: root.pads.length ? root.pads.map((p, i) => (i + 1) + "  " + p.family + "  " +
                    p.id.slice(-4) + (p.visible ? "" : qsTr(" (hidden)"))).join("     /     ") : qsTr("Top face button or F5 to refresh controllers")
                color: "#abbcce"
                font.pixelSize: 18
            }
            Text {
                text: root.status
                color: "#5fd8ba"
                textFormat: Text.PlainText
                font.pixelSize: 18
                width: 916
                wrapMode: Text.WordWrap
                maximumLineCount: 3
                elide: Text.ElideRight
            }
        }
    }
}
