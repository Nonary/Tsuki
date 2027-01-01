import QtQuick

// Shared offline services. Main resolves these properties instead of native clients.
Item {
    id: mocks
    property bool holdPluginState: false
    readonly property alias backend: clientMock
    readonly property alias discovery: discoveryMock
    readonly property alias artwork: artworkMock
    readonly property alias prefs: preferencesMock
    property alias uiProviderId: preferencesMock.uiProviderId
    readonly property alias releaseCheck: updatesMock

    QtObject {
        id: clientMock
        property QtObject plugins: QtObject {
            // Mirror the bridge boundary, not the package manager. Tests supply
            // snapshots as backend replies so pending/failed operations cannot
            // appear successful just because a button was pressed.
            property var installed: []
            property var available: []
            property var repositories: []
            property var providers: []
            property var settingsPages: []
            property var choices: []
            property var preview: ({})
            property bool loaded: false
            property bool busy: false
            property bool ok: false
            property string action: ""
            property string target: ""
            property string phase: ""
            property int percent: -1
            property string message: ""
            property string code: ""
            signal changed()

            property var calls: []
            property bool localFiltersAllowed: false
            property var localFiles: []
            function localFilters() { return {path: "/private/inbox", names: localFiles}; }
            property var initial: ({installed: [], available: [], repositories: [], providers: []})
            function run(command, args) {
                if (busy) return;
                args = args || [];
                calls = calls.concat([{action: command, args: args.slice()}]);
                action = command;
                target = command === "install" ? args[1] : (args[0] || "");
                phase = ""; percent = -1; code = ""; message = ""; ok = false;
                preview = ({}); busy = true; changed();
                if (command === "state" && !mocks.holdPluginState) Qt.callLater(() => {
                    if (busy && action === "state") finish({ok: true, state: initial});
                });
            }
            function progress(stage, value) {
                phase = stage; percent = value; changed();
            }
            function finish(reply) {
                if (!busy) throw new Error("No pending plugin request");
                if (reply.ok && reply.state) {
                    installed = reply.state.installed;
                    available = reply.state.available;
                    repositories = reply.state.repositories;
                    providers = reply.state.providers;
                    settingsPages = reply.state.settings ? reply.state.settings.pages : [];
                    choices = reply.state.choices || [];
                    initial = reply.state;
                    loaded = true;
                }
                ok = reply.ok; code = reply.code || (ok ? "ok" : "failed");
                message = reply.message || ""; preview = reply.preview || ({});
                phase = ""; percent = -1; busy = false; changed();
            }
            function cancel() {
                if (busy && (action === "preview" || action === "state"))
                    finish({ok: false, code: "cancelled", message: "Request cancelled."});
            }
        }
        property var activePluginIds: []
        property var activePluginRevisions: ({})
        property var activePluginNames: []
        property var calibration: null
        property int requests: 0
        property string command
        property string lastEndpoint
        property var lastArgs: []
        signal snapshot(string name, var games, string selected)
        signal streamConnected
        signal launchWarning(string code)
        signal stageChanged(string stage)
        function disconnectLocal(){}
        property int pairCancellations: 0
        function cancelPair(){ pairCancellations++; done(false); }
        signal availability(string ep,string state,string identity)
        function autoDiscovery(){return false}
        property string lastChecked: ""
        function checkAddress(ep){ lastChecked = ep; return true; }
        signal exported(bool ok,string result)
        signal pairingPin(string pin)
        signal pairingQr(string modules, int side)
        signal done(bool ok)
        signal message(string text)
        function run(cmd, ep, args) {
            requests++;
            command = cmd;
            lastEndpoint = ep;
            lastArgs = args;
            return true;
        }
        function reducedMotion() {
            return false;
        }
        property var seatState: ({})
        function launchOptions() { return seatState; }
        function setLaunchPreference(value) {
            seatState = Object.assign({}, seatState, {always: value});
            return true;
        }
        function lastInfo(ep){return ({})}
        function savedPcs() {
            return ({});
        }
        property var input: ({})
        function saveVideoProfile(ep, profile) {}
        property bool acceptEndpoint: true
        function validEndpoint(ep) { return !!ep && acceptEndpoint }
        property string directId: ""
        function directApp() {
            return directId;
        }
        property var hiddenIds: []
        function hiddenApps() {
            return hiddenIds;
        }
        function idleLibrary() {
            return true;
        }
        function exitingViewer() {
            return false;
        }
        property var lastVideo: ({})
        property var profiles: ({})
        function saveVideo(ep, values) { profiles[ep] = values; lastVideo = values; }
        function diagnosticsDir() { return "/tmp/Tsuki Test/vrr-diagnostics"; }
        function videoProfile(ep) {
            return profiles[ep] || profiles[""] || ({input});
        }
        function rememberedLibrary() {
            return "";
        }
        function libraryIdentity() {
            return "abcd";
        }
        function savedHost() {
            return "";
        }
        function preference(ep, name) {
            return false;
        }
        property var vrrSettings: ({})
        function saveVrr(ep, settings) { vrrSettings[ep] = settings; }
        function vrr(ep) {
            return vrrSettings[ep] || "0,8ms,9950,120,500,1";
        }
        property var recentlyPlayed: ["4294967294"]
        function recentIds() {
            return recentlyPlayed;
        }
        function selectApp(id) {
        }
    }
    QtObject {
        id: discoveryMock
        signal candidate(string endpoint, string name)
        signal finished
        property int scans: 0
        function scan() {
            scans++;
        }
    }
    QtObject {
        id: artworkMock
        signal ready(string id, string url)
        function reset(ep) {
        }
        property var revisions: []
        function setRevisions(games) { revisions = games.map(game => game.artworkRevision || ""); }
        property var hits: ({})
        property var queued: []
        function cached(id) { return hits[id] || ""; }
        function queue(id) { queued.push(id); }
    }
    QtObject {
        id: preferencesMock
        // Empty when loading a scene directly, without a packaged UI binding.
        property string uiProviderId: ""
        property var refreshRates: [120]
        property bool testMode: false
        property bool sandboxCorePlugins: true
        property bool restrictedScene: false
        property bool activeCoreSandbox: true
        property bool automaticPluginUpdates: true
        property bool pluginGuestAdmin: false
        property string pluginGpu: ""
        property string drawGpu: ""
        property string drawResourceOwner: ""
        property string reviewOwner: ""
        function prepareDrawResources(id, data, translator) {
            reviewOwner = data && drawGpu.startsWith(id + "=") ? id : "";
            return reviewOwner ? "review" : "";
        }
        function cancelDrawResources() { reviewOwner = ""; }
        function saveDrawResources(token) {
            if (!reviewOwner || token !== "review") return false;
            drawResourceOwner = reviewOwner;
            return true;
        }
        function forgetDrawResources() { drawResourceOwner = ""; return true; }
        readonly property var pluginGpus: ["0000:00:02.0", "0000:01:00.0"]
        function pluginGpuLabel(pci) { return (pci === pluginGpus[0] ? "Intel · " : "NVIDIA · ") + pci; }
        property string language: "auto"
        property var languages: [{key: "de", label: "Deutsch"}, {key: "en", label: "English"}]
        property string displayMode: "windowed"
        property bool controllerFullscreen: true
    }
    QtObject {
        id: updatesMock
        property string stateName: "Idle"
        property string version: "7.0.0-dev.0"
        property string pendingVersion: "7.0.0"
        property int requests: 0
        property int downloads: 0
        property bool notifyPrereleases: false
        property bool automaticChecks: true
        function check() { requests++; stateName = "Checking"; }
        function openDownload() { downloads++; return true; }
        function dismiss() { stateName = "Dismissed"; }
    }
}
