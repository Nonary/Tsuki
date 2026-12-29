import QtQuick

// A single compiled scene exercises both adapters. Each request is gated by
// the previous public reply, independently of the trusted test observations.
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
    readonly property bool isolated: launcherPreferences.restrictedScene
    property bool candidate: false
    property bool scanned: false
    property bool pin: false
    property bool qr: false
    property bool leaked: false
    property bool approved: false
    property bool rejected: false
    property bool connected: false
    property bool probed: false
    property bool woken: false
    property bool profileDone: false
    property bool cancelling: false
    property bool readResponse: false
    property int refusals: 0
    property int views: 0
    property int snapshots: 0
    property int changes: 0
    property int ratesChanged: 0
    property string oldSeat: ""
    property string identity: ""
    property bool gamepadConnected: false
    property string inputs: ""
    onGamepadConnectedChanged: inputs += gamepadConnected ? "on" : "off"
    function markPhysicalInput(method) { inputs += method; }

    function initialState() {
        const pc = backend.lastInfo(ep);
        return inputs === "onmouseoffkeyboardxbox" &&
            launcherPreferences.uiProviderId === "core.launcher-ui.lifecycle" &&
            backend.savedHost() === ep && backend.rememberedLibrary() === ep &&
            backend.savedPcs()[ep] === "Sample PC" && !backend.autoDiscovery() &&
            backend.reducedMotion() && backend.validEndpoint(ep) &&
            (isolated ? pc.canWake && !pc.mac : pc.mac === "02:12:34:56:78:9a");
    }
    function request(cmd, address, args) {
        approved = false;
        rejected = false;
        backend.run(cmd, address, args);
    }
    Connections {
        target: scene.launcherPreferences
        function onLanguageChanged() { scene.changes |= 1; }
        function onDisplayModeChanged() { scene.changes |= 2; }
        function onControllerFullscreenChanged() { scene.changes |= 4; }
        function onTestModeChanged() { scene.changes |= 8; }
        function onRefreshRatesChanged() { scene.ratesChanged++; }
    }
    Connections {
        target: discovery
        function onCandidate(address, name) {
            scene.candidate = address === "192.0.2.8" && name === "Candidate" && !backend.savedPcs()[address];
        }
        function onFinished() { scene.scanned = true; }
    }
    Connections {
        target: scene.wizard
        function onChanged() {
            if (scene.wizard.busy && scene.wizard.stopping && scene.wizard.message)
                scene.cancelling = true;
        }
    }
    Connections {
        target: backend
        ignoreUnknownSignals: true // Worker-only notifications for asynchronous edits.
        function onLibraryViewChanged() { scene.views++; }
        function onStreamProfileChanged(address, ok) { scene.profileDone = !address && ok; }
        function onAvailability(address, status, id) {
            if (address === scene.ep && status === "paired") scene.identity = id;
        }
        function onPairingPin(value) { scene.pin = true; }
        function onPairingQr(modules, side) { scene.qr = true; }
        function onMessage(text) {
            if (text.includes("8765") || text.includes("01".repeat(220)) ||
                (scene.isolated && (text.includes("secret") || text.includes("private"))))
                scene.leaked = true;
            if (text === "Tsuki declined this launcher request.") scene.refusals++;
            if (text === "Wake packet sent.") scene.woken = true;
            if (scene.isolated ? text === "Unverified PC response. Game running. Reports paired." :
                                 text.startsWith("unverified host:") && text.includes("paired true"))
                scene.probed = true;
        }
        function onSnapshot(name, games, selected) {
            const opts = backend.launchOptions();
            const info = backend.lastInfo(scene.ep);
            if (name === "PC" && games.length === 2 && selected === "43" &&
                games[0].appid === "42" && games[0].running && !games[1].running &&
                backend.libraryIdentity() === "61" && backend.recentIds().join(",") === "42" &&
                !backend.idleLibrary() && info.game === "42" && info.sleep &&
                (!scene.isolated || (info.canWake && !info.mac && !info.id && !info.httpsPort)) &&
                opts.state === "local" && opts.isolatedGame === "43" &&
                (!scene.isolated || (opts.generation.length === 32 && opts.generation !== scene.oldSeat &&
                                      opts.generation !== "0123456789abcdef0123456789abcdef"))) {
                if (!scene.snapshots) scene.oldSeat = opts.generation;
                scene.snapshots++;
            }
        }
        function onOperationReply(reply) { scene.readResponse = true; }
        function onStreamConnected() {
            scene.connected = backend.viewerConnected();
            if (scene.connected) backend.disconnectLocal();
        }
        function onDone(ok) { scene.approved = ok; scene.rejected = !ok; }
    }
    function routePadButton(family, step) {
        switch (step) {
        case "capture":
            inputs += family;
            break;
        case "scan":
            if (initialState()) discovery.scan();
            break;
        case "stop": discovery.stop(); break;
        case "decline":
            if (scanned && !candidate && isolated) request("pair", ep, []);
            break;
        case "pair":
            if (scanned && !candidate && (!isolated || (rejected && refusals === 1)))
                request("pair", ep, []);
            break;
        case "cancel":
            if (!leaked && (isolated ? !pin && !qr : pin && qr)) backend.cancelPair();
            break;
        case "check":
            if (rejected && !leaked && (!isolated || (!pin && !qr))) backend.checkAddress(ep);
            break;
        case "configure":
            if (identity === "61") wizard.configure(ep, identity, 60, 1);
            break;
        case "bandwidth":
            if (wizard.canProbe && !wizard.busy && !wizard.stopping) wizard.testBandwidth();
            break;
        case "stopTest":
            if (wizard.busy && !wizard.stopping && wizard.message) wizard.stop();
            break;
        case "closeTest":
            if (cancelling && !wizard.busy && !wizard.stopping && !wizard.bandwidthReady && !wizard.resultsReady)
                wizard.closeWizard();
            break;
        case "mismatch":
            if (initialState()) request("restore-library", ep, []);
            break;
        case "unchanged":
            if (rejected && !snapshots && !backend.libraryIdentity() && initialState() &&
                launcherPreferences.language === "auto" && launcherPreferences.languages.some(l => l.key === "en") &&
                launcherPreferences.refreshRates.length && launcherPreferences.refreshRates.every(v => v >= 10 && v <= 9999)) {
                launcherPreferences.language = "en";
                launcherPreferences.language = "unknown";
                launcherPreferences.displayMode = "maximized";
                launcherPreferences.controllerFullscreen = false;
                launcherPreferences.testMode = true;
                backend.setReducedMotion(false);
            }
            break;
        case "settings":
            if (changes === 15 && !backend.reducedMotion() && launcherPreferences.language === "en" &&
                !launcherPreferences.controllerFullscreen && launcherPreferences.displayMode === "maximized" &&
                launcherPreferences.testMode) backend.setAutoDiscovery(true);
            break;
        case "rates":
            if (ratesChanged === 1 && launcherPreferences.refreshRates.join(",") === "73")
                backend.setAutoDiscovery(false);
            break;
        case "restore":
            if (scanned && candidate && initialState()) request("restore-library", ep, []);
            break;
        case "refresh":
            if (approved && snapshots === 1) request("refresh-library", ep, []);
            break;
        case "probe":
            if (approved && snapshots === 2) request("probe", ep, []);
            break;
        case "demo":
            if (approved && probed && !leaked) request("demo-video", "", ["--stats"]);
            break;
        case "sleep":
            if (approved && backend.lastInfo(ep).sleep) request("sleep", ep, []);
            break;
        case "read":
            if (approved) {
                approved = false;
                backend.peerOperation(ep, {operation: "sample"});
            }
            break;
        case "cancelRead": backend.cancelPeerOperation(); break;
        case "stream":
            if (rejected && !readResponse) request("stream", ep, ["42", "--resume"]);
            break;
        case "staleSeat":
            if (approved && connected && isolated && !backend.exitingViewer())
                request("ui-quit-session-v1", ep, ["43", "core.multiseat", oldSeat]);
            break;
        case "seat":
            if (connected && (isolated ? rejected && refusals === 1 : approved))
                request("ui-quit-session-v1", ep, ["43", "core.multiseat", backend.launchOptions().generation]);
            break;
        case "console":
            if (approved) request("ui-quit-session-v1", ep, ["42"]);
            break;
        case "direct":
            if (approved) backend.setDirect("43");
            break;
        case "clear":
            if (backend.directApp() === "43") backend.setDirect("");
            break;
        case "hide":
            if (!backend.directApp()) backend.setHidden("43", true);
            break;
        case "show":
            if (backend.hiddenApps().includes("43")) backend.setHidden("43", false);
            break;
        case "prefer":
            if (!backend.hiddenApps().length) backend.setLaunchPreference(true);
            break;
        case "default":
            if (backend.launchOptions().always && (!isolated || views === 5))
                backend.saveVideo("", {codec: "hevc", kbps: 22000, pace: 0});
            break;
        case "rename":
            if ((!isolated || profileDone) && backend.videoProfile("").kbps === 22000 &&
                backend.videoProfile(ep).kbps === 22000) backend.rememberPc(ep, "Study");
            break;
        case "wake":
            if (backend.savedPcs()[ep] === "Study") backend.wakePc(ep);
            break;
        case "discover":
            if (!isolated || woken) backend.setAutoDiscovery(true);
            break;
        case "forget":
            if (backend.autoDiscovery()) backend.forgetPc(ep);
            break;
        case "finish":
            if (!backend.savedPcs()[ep] && !backend.savedHost() && !backend.rememberedLibrary() &&
                (!isolated || !backend.libraryIdentity())) backend.setAutoDiscovery(false);
            break;
        }
        return 0;
    }
}
