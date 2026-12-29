import QtQuick

// Exercise one scene binary in both modes. Each step requires the preceding
// reply to have reached this QML instance before it requests the next effect.
Window {
    id: scene
    required property var cliRequest
    required property var launcherPreferences
    required property var launcherUpdates
    visible: true
    width: 1280
    height: 720
    readonly property string ep: "192.0.2.4"
    readonly property var wizard: backend.calibration
    readonly property var actions: backend.actions
    readonly property bool isolated: launcherPreferences.restrictedScene
    property string identity: ""
    property string result: ""
    property string busySequence: ""
    property bool saved: false
    property bool started: false
    property bool connected: false
    property bool warning: false
    property bool stage: false
    property bool ok: false
    property var reply
    property string cover: ""
    property bool selecting: false
    Image {
        id: thumbnail
        source: scene.cover
        onStatusChanged: scene.selectWhenReady()
    }
    onOkChanged: selectWhenReady()
    function selectWhenReady() {
        if (!selecting || !ok || thumbnail.status !== Image.Ready) return;
        if ((isolated ? cover.startsWith("data:image/png;base64,") : cover.startsWith("file:")) &&
            backend.libraryIdentity() === identity && backend.rememberedLibrary() === ep &&
            backend.serverFields().Hint.join(",") === "one,two" &&
            backend.serverFieldOverflow().join(",") === "LongList" &&
            backend.launchOptions().state === "local" &&
            (!isolated || backend.launchOptions().generation !== "0123456789abcdef0123456789abcdef")) {
            selecting = false;
            backend.selectApp("42");
        }
    }
    Connections {
        target: scene.actions
        function onBusyChanged() { scene.busySequence += scene.actions.busy ? "1" : "0"; }
        function onFinished(action, success, value) {
            scene.result = action + (success ? "-yes" : "-no");
        }
    }
    Connections {
        target: artwork
        function onReady(app, url) {
            if (app === "42" && artwork.cached(app) === url) scene.cover = url;
        }
    }
    Connections {
        target: scene.wizard
        function onProfileApplied(address) { scene.saved = address === scene.ep; }
    }
    Connections {
        target: backend
        function onAvailability(address, status, id) {
            if (address === scene.ep && status === "paired") scene.identity = id;
        }
        function onSnapshot(name, games, selected) {
            artwork.reset(scene.ep, backend.libraryIdentity());
            artwork.setRevisions(games);
            artwork.queue(games[0].appid);
        }
        function onOperationReply(value) { scene.reply = value; }
        function onStartFields(fields) { scene.started = fields.Hint[0] === "one"; }
        function onStageChanged(text) { scene.stage = text === "Starting"; }
        function onLaunchWarning(code) { scene.warning = code === "notice"; }
        function onStreamConnected() { scene.connected = true; }
        function onDone(success) { scene.ok = success; }
    }
    function routePadButton(family, step) {
        // The harness will time out on a missing effect or an unexpected
        // rejection. Never mark success from the immediate queue result.
        switch (step) {
        case "check":
            if (launcherPreferences.uiProviderId === "core.launcher-ui.routes" &&
                backend.validEndpoint(ep) && backend.savedPcs()[ep] === "Sample PC" &&
                actions.version === 1 && !backend.autoDiscovery()) backend.checkAddress(ep);
            break;
        case "configure":
            if (identity === "61") wizard.configure(ep, identity, 60, 1);
            break;
        case "bandwidth":
            if (wizard.canProbe && wizard.endpoint === ep && !wizard.busy && !wizard.stopping)
                wizard.testBandwidth();
            break;
        case "decoder":
            if (wizard.bandwidthReady && wizard.budget.usable === 100000 && !wizard.budget.proof)
                wizard.testDecoder();
            break;
        case "back":
            if (wizard.resultsReady && wizard.cells[3].wire === 95000) wizard.back();
            break;
        case "verify":
            if (wizard.resultsReady && wizard.cells[3].wire === 95000 && wizard.cells[3].ms === 19)
                wizard.apply(3);
            break;
        case "library":
            if (saved && backend.videoProfile(ep).kbps === 95000) {
                wizard.closeWizard();
                backend.run("ui-library-v3", ep, []);
            }
            break;
        case "select":
            selecting = true;
            selectWhenReady();
            break;
        case "direct":
            busySequence = "";
            actions.setDirect(ep, "42");
            break;
        case "rejectHide":
            if (result === "setDirect-yes" && backend.directApp() === "42" && busySequence === "10")
                actions.setHidden(ep, "42", true);
            break;
        case "clearDirect":
            if (result === "setHidden-no" && !backend.hiddenApps().length) actions.setDirect(ep, "");
            break;
        case "hide":
            if (result === "setDirect-yes" && !backend.directApp()) actions.setHidden(ep, "42", true);
            break;
        case "unhide":
            if (result === "setHidden-yes" && backend.hiddenApps().includes("42")) actions.setHidden(ep, "42", false);
            break;
        case "prefer":
            if (!backend.hiddenApps().length) actions.setLaunchPreference(ep, true);
            break;
        case "resetPreference":
            if (result === "setLaunchPreference-yes" && backend.launchOptions().always)
                actions.setLaunchPreference(ep, false);
            break;
        case "legacy":
            if (!backend.launchOptions().always) {
                backend.saveVideo(ep, {codec: "hevc", kbps: 22000, pace: 0});
                backend.saveVrr(ep, "1,8ms,9950,120,500,1");
                backend.savePreference(ep, "overlay", true);
            }
            break;
        case "override":
            if (backend.vrr(ep) === "1,8ms,9950,120,500,1" && backend.preference(ep, "overlay") &&
                backend.videoProfile(ep).kbps === 22000)
                actions.saveStream(ep, "42", {video: {kbps: 33000}});
            break;
        case "clearGame":
            if (result === "saveStream-yes") actions.clearGame(ep, "42");
            break;
        case "read":
            ok = false;
            if (result === "clearGame-yes") backend.peerOperation(ep, {operation: "sample"});
            break;
        case "stream":
            if (ok && reply.status === 409 && reply.body === "616263" && (!isolated || !reply.private)) {
                ok = false;
                backend.runWithFields("stream", ep, ["42", "--launch"], {values: {Mode: "m1"}});
            }
            break;
        case "rename":
            if (ok && started && connected && stage && warning && backend.viewerConnected() && !backend.exitingViewer())
                actions.renamePc(ep, "Room");
            break;
        case "discover":
            if (result === "renamePc-yes" && backend.savedPcs()[ep] === "Room") actions.setAutoDiscovery(true);
            break;
        case "forget":
            if (result === "setAutoDiscovery-yes" && backend.autoDiscovery()) actions.forgetPc(ep);
            break;
        case "finish":
            if (result === "forgetPc-yes" && !backend.savedPcs()[ep] &&
                (!isolated || (!backend.libraryIdentity() && !artwork.cached("42"))))
                actions.setAutoDiscovery(false);
            break;
        }
        return 0;
    }
}
