import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Streaming.Ui 1.0 as Ui
import "ConsoleStyle.js" as Style
import "ConsoleKeyboardService.js" as Keyboard
import "PopupFocus.js" as PopupFocus
import "LaunchPlugins.js" as LaunchPlugins

ApplicationWindow {
    id: win
    function showLauncher() {
        if (hosted) windowMode.override = 1;
        // Give the compositor the requested state on the first surface commit.
        // An initial windowed configure can otherwise undo a queued fullscreen.
        const mode = windowMode.resolvedMode(gamepadConnected);
        visibility = mode === "fullscreen" ? Window.FullScreen :
                     mode === "maximized" ? Window.Maximized : Window.Windowed;
        windowMode.start();
    }
    width: 1280
    height: 720
    minimumWidth: 640
    minimumHeight: 480
    title: "Tsuki"
    color: TsukiTheme.canvas
    required property var launcherPreferences
    required property var launcherUpdates
    readonly property bool restrictedScene: launcherPreferences.restrictedScene === true
    property var cliRequest: ({})
    readonly property bool hosted: !!cliRequest.serviceEndpoint
    // Only the trusted display host supplies this checked, data-only layout.
    // The native sidecar and standalone QML tests retain their own defaults.
    property var launcherLayout: null
    readonly property var sectionOrder: (launcherLayout ? Array.from(launcherLayout.sections) : [0, 1, 2])
        .filter(section => !hosted || section !== 0)
    readonly property var categoryOrder: launcherLayout ? Array.from(launcherLayout.categories) : [0, 1, 2, 3, 4, 5, 6, 7, 8]
    // Presence controls density; the last input method controls focus cues.
    // In particular, moving the mouse must not shrink a handheld launcher.
    property bool gamepadConnected: false
    readonly property bool compactDesktop: !gamepadConnected
    readonly property bool desktopPreferences: !gamepadConnected ||
        (LauncherNavigation.inputMethod !== "controller" && LauncherNavigation.inputMethod !== "touch")
    background: NightBackdrop {
        subdued: win.route === "settings" || (win.route === "pcs" && !pcsPage.empty)
    }
    FontLoader { source: "assets/Inter.ttf" }
    font.family: TsukiTheme.face
    font.pixelSize: Style.typeSize("body", win)
    palette.window: TsukiTheme.canvas
    palette.windowText: TsukiTheme.text
    palette.base: TsukiTheme.surface
    palette.alternateBase: TsukiTheme.panel
    palette.text: TsukiTheme.text
    palette.button: TsukiTheme.raised
    palette.buttonText: TsukiTheme.text
    palette.placeholderText: TsukiTheme.caption
    palette.highlight: TsukiTheme.text
    palette.highlightedText: TsukiTheme.canvas
    palette.toolTipBase: TsukiTheme.panel
    palette.toolTipText: TsukiTheme.text
    readonly property bool sessionOwnsInput: task === "stream" || sessionHidden
    property int visibleModalCount: 0
    function trackLauncherDialog(visible) { visibleModalCount += visible ? 1 : -1; }
    function markPhysicalInput(method) {
        if (!sessionOwnsInput)
            LauncherNavigation.inputMethod = method;
        if (method === "keyboard")
            PopupFocus.keepModalFocus(win, Overlay.overlay);
    }
    function controllerLabel(action) {
        return LauncherNavigation.label(action, inputs.swapPad);
    }
    // Resolve positional buttons to commands first. Controls that own a key
    // protocol (text fields, popups, editors) receive one local key pulse.
    function routePadButton(family, button) {
        if (sessionOwnsInput || !visible || !active)
            return 0;
        let action = LauncherNavigation.padAction(family, button, inputs.swapPad);
        let dialog = PopupFocus.topModal(win);
        if (task && !dialog)
            return 0;
        if (dialog) {
            if (!dialog.opened)
                return 0;
            PopupFocus.keepModalFocus(win, Overlay.overlay);
            if (typeof dialog.handlePadAction === "function" && dialog.handlePadAction(action))
                return 0;
            if (dialog.tabNavigation && (action === "up" || action === "down") &&
                    PopupFocus.stepWithin(dialog, action === "down"))
                return 0;
        }
        if (!modalOpen && !task) {
            if (action === "confirm" && fullscreen.activeFocus) {
                toggleFullscreen();
                return 0;
            }
            if (settingsRows.activeFocus) {
                if (pluginRows.visible && !settingsPage.openPicker && (action === "l" || action === "r")) {
                    const tabs = ["installed", "available", "core", "repositories"];
                    const next = tabs.indexOf(pluginRows.tab) + (action === "l" ? -1 : 1);
                    pluginRows.changeTab(tabs[(next + tabs.length) % tabs.length]);
                    return 0;
                }
                if ((action === "up" || action === "down") && category !== 8) {
                    stepRow(action === "down" ? 1 : -1);
                    return 0;
                }
                if (action === "confirm" && settingsPage.activeRow === rateButton) {
                    rateButton.activateSetting();
                    return 0;
                }
            }
            if (action === "done" && route === "pcs") { scan(); return 0; }
            if (action === "done" && route === "library" && quitAppId && !gameSearch.activeFocus) {
                confirmHostQuit(quitAppId);
                return 0;
            }
            if (action === "back") { back(); return 0; }
            if (action === "l" || action === "r") { cycle(action === "l" ? -1 : 1); return 0; }
        }
        const pickerOpen = settingsPage.openPicker !== null;
        const stepFocus = dialog ? dialog.tabNavigation : LauncherNavigation.tabMode &&
            !(pickerOpen || header.focusWithin || notice.focusWithin || pcsPage.activeFocus ||
              categoryRail.activeFocus || settingsRows.activeFocus || browser.shelfFocused ||
              gameSearch.activeFocus || PopupFocus.contains(emptyScroll, activeFocusItem));
        return ({confirm: Qt.Key_Return, back: Qt.Key_Escape, options: Qt.Key_Menu,
                 done: Qt.Key_Hangup, l: Qt.Key_PageUp, r: Qt.Key_PageDown,
                 up: stepFocus && !pickerOpen ? Qt.Key_Backtab : Qt.Key_Up,
                 down: stepFocus && !pickerOpen ? Qt.Key_Tab : Qt.Key_Down,
                 left: Qt.Key_Left, right: Qt.Key_Right})[action] || 0;
    }
    property string route: "pcs"
    property string previous: "pcs"
    // Model key only: never assign this key to the real backend endpoint.
    readonly property string demoKey: "local:demo"
    property bool demoSelected: false
    function syncDemoPc() {
        if (cli.active || hosted) return;
        for (let i = 0; i < pcs.count; ++i) {
            if (pcs.get(i).endpoint !== demoKey) continue;
            if (!launcherPreferences.testMode) {
                if (demoSelected) {
                    selectHost("");
                    if (route === "library") navigate("pcs");
                    if (previous === "library") previous = "pcs";
                }
                pcs.remove(i);
            }
            return;
        }
        if (launcherPreferences.testMode)
            pcs.insert(0, {endpoint: demoKey, label: qsTr("Demo PC"), status: "paired", identity: ""});
    }
    Connections {
        target: win.launcherPreferences
        function onTestModeChanged() { win.syncDemoPc(); }
    }
    property string endpoint: ""
    property string hostName: ""
    property string task: ""
    property string note: ""
    property string dismissedModuleNotice: ""
    property string detailId: ""
    property bool tracing: false
    property bool exporting: false
    property string exportNote: ""
    property bool autoDiscover: !hosted && backend.autoDiscovery()
    readonly property var launcherActions: backend.actions?.version === 1 ? backend.actions : null
    property int pollIndex: 0
    property bool libraryGone: false
    property string pcStatus: "checking"
    function statusLabel(s) {
        return ({
                checking: qsTr("Checking…"),
                unavailable: qsTr("Unavailable or offline"),
                candidate: qsTr("Pairing required"),
                paired: qsTr("Online · paired"),
                unsupported: qsTr("Incompatible host"),
                unverified: qsTr("Could not verify pairing")
            })[s] || qsTr("Unknown");
    }
    function wake() {
        if (launcherActions) {
            win.note = launcherActions.wakePc(endpoint) ? qsTr("Confirm the wake request in Tsuki.") : qsTr("The wake request could not start.");
            return;
        }
        win.note = backend.wakePc(endpoint) ? qsTr("Wake packet sent. Waiting for the PC to come online.") : qsTr("Could not send a wake packet for this address.");
    }
    function removePc(ep) {
        if (endpoint === ep) selectHost("");
        for (let i = 0; i < pcs.count; ++i) {
            if (pcs.get(i).endpoint !== ep) continue;
            pcs.remove(i);
            break;
        }
        focusPage();
    }
    function updateDiscovery(enabled) {
        autoDiscover = enabled;
        if (enabled) scan();
        else discovery.stop();
    }
    Connections {
        target: win.launcherActions
        function onFinished(action, ok, value) {
            if (action === "wake")
                win.note = ok ? qsTr("Wake packet sent. Waiting for the PC to come online.") : qsTr("The wake packet was not sent.");
            else if (action === "setAutoDiscovery") {
                if (ok) win.updateDiscovery(value.enabled);
                else win.autoDiscover = backend.autoDiscovery();
            } else if (action === "forgetPc" && ok) win.removePc(value.ep);
            else if (action === "renamePc" && ok) win.candidate(value.ep, value.label);
            else if (["setDirect", "setHidden", "setLaunchPreference"].includes(action) &&
                     value.ep === win.endpoint && value.identity === backend.libraryIdentity()) {
                win.launchSnapshot = backend.launchOptions();
                win.directId = backend.directApp();
                if (action === "setHidden") win.rebuild(win.detailId);
            }
            if (!ok && ["renamePc", "forgetPc", "setDirect", "setHidden",
                        "setLaunchPreference", "setAutoDiscovery"].includes(action))
                win.note = qsTr("No change was saved.");
        }
    }
    Connections {
        target: backend
        ignoreUnknownSignals: true
        function onStreamProfileChanged(ep, saved) {
            if (!saved && ep === win.endpoint) win.restoreStreamSettings();
        }
    }
    property string pendingActivation: ""
    property string pendingRestore: ""
    function checkPc(ep) {
        selectHost(ep);
        pendingRestore = "";
        pendingActivation = ep;
        note = "";
        // If the poller is busy, onAvailability gives this PC the next slot.
        backend.checkAddress(ep);
    }
    function activatePc(ep) {
        pendingRestore = "";
        selectHost(ep);
        if (pcStatus === "checking") {
            checkPc(ep);
            return;
        }
        pendingActivation = "";
        if (pcStatus === "unavailable") {
            if (pcInfo.canWake || pcInfo.mac)
                wake();
            else
                pcActions.open();
        } else if (pcStatus === "candidate" || pcStatus === "unverified")
            pairing.open();
        else if (pcStatus === "unsupported")
            win.note = qsTr("The host does not advertise a supported video format.");
        else
            browse(ep);
    }
    function dropUnavailable() {
        if (libraryGone && !modalOpen && !task) {
            libraryGone = false;
            launchSnapshot = {};
            hostName = "";
            apps.clear();
            recent.clear();
            catalog = [];
            artwork.reset("", "");
            route = "pcs";
            note = qsTr("The selected library is no longer available. Check or wake the PC, or choose another.");
            focusPage();
        }
    }
    onModalOpenChanged: if (!modalOpen)
        Qt.callLater(dropUnavailable)
    Timer {
        interval: 2500
        repeat: true
        running: !cli.active && win.visible && win.active && !win.task && pcs.count > 0
        onTriggered: {
            let ep = calibrationWizard.testingEndpoint || (win.route === "library" ? win.endpoint : pcs.get(win.pollIndex++ % pcs.count).endpoint);
            if (ep && ep !== win.demoKey) backend.checkAddress(ep);
        }
    }
    Timer {
        interval: 30000
        repeat: true
        running: !cli.active && win.autoDiscover && win.visible && win.active
        onTriggered: win.scan()
    }
    property bool scanning: false
    property bool scanned: false
    Shortcut {
        sequence: "F5"
        enabled: win.route === "pcs" && !win.modalOpen && !win.task && !win.scanning
        onActivated: win.scan()
    }
    property bool allowClose: false
    property int launcherVisibility: Window.Windowed
    property bool sessionHidden: false
    property alias recentActive: browser.recentActive
    readonly property alias shelf: browser.allShelf
    readonly property alias recentShelf: browser.recentShelf
    property var pcInfo: ({})
    property var launchSnapshot: ({})
    readonly property var launchContext: Object.freeze({hosted: win.hosted})
    function actionsFor(appId) {
        return LaunchPlugins.project(launchSnapshot, hostName, demoSelected,
            Object.freeze({hosted: launchContext.hosted, appId, runningAppId: win.runningAppId}));
    }
    readonly property var launchModel: actionsFor(browser.selectedApp.appid)
    readonly property string quitAppId: launchModel.quitAppId || runningAppId
    property var catalog: []
    readonly property string runningAppId: !hosted && !demoSelected && hostName ?
        (catalog.find(game => game.running)?.appid || (pcInfo.game !== "0" ? pcInfo.game : "") || "") : ""
    property string noteBeforeLibraryRefresh: ""
    property string directId: ""
    property bool allApps: false
    property bool restoring: false
    property bool allowDirectLaunch: false
    property bool loading: false
    property int category: 0
    property string libraryState: ""
    readonly property var categories: [qsTr("Video"), qsTr("Audio"), qsTr("Input & Controllers"), qsTr("Host"), qsTr("Interface"), qsTr("Diagnostics"), qsTr("Advanced"), qsTr("About"), qsTr("Plugins")]
    readonly property bool modalOpen: cli.active || visibleModalCount > 0 || segue.visible || address.visible || pairing.visible || details.visible || quitDialog.visible || quitHostSession.visible || settingsPage.openPicker !== null || modeRows.customEditorOpen || bitrateEditor.visible || pcActions.visible || hostDetails.visible || sleepPc.visible || renamePc.visible || deletePc.visible || calibrationWizard.visible
    property bool reducedMotion: backend.reducedMotion()
    property alias hostWindowMode: windowMode.hostMode
    readonly property string controllerWindowMode: windowMode.resolvedMode(true)
    LauncherWindowMode {
        id: windowMode
        window: win
        preferences: win.launcherPreferences
        onModeRequested: mode => backend.windowModeRequested(mode)
        modes: win.launcherLayout ? win.launcherLayout.modes : null
        suspended: win.sessionHidden || win.task === "stream"
    }
    LauncherPageFade {
        id: pageFade
        reducedMotion: win.reducedMotion
        activePage: win.route === "settings" ? settingsPage : win.route === "library" ? libraryPage : pcsPage
    }
    onGamepadConnectedChanged: if (gamepadConnected) windowMode.controllerConnected()
    function scan() {
        if (!hosted && !scanning) {
            if (findPcs.activeFocus) pcsPage.focusContent();
            scanning = true;
            discovery.scan();
        }
    }
    function candidate(ep, name) {
        const saved = backend.savedPcs()[ep];
        name = saved && saved !== ep ? saved : (name || ep);
        // Match the PC rail's alphabetical order even when discovery replies
        // out of order or a saved host is renamed. Keep its live status roles.
        let existing = -1, destination = 0;
        for (let i = 0; i < pcs.count; ++i) {
            const row = pcs.get(i);
            if (row.endpoint === ep) existing = i;
            else {
                const byName = row.label.toLocaleLowerCase().localeCompare(name.toLocaleLowerCase());
                if (row.endpoint === demoKey || byName < 0 || (byName === 0 && row.endpoint < ep)) ++destination;
            }
        }
        if (existing >= 0) {
            pcs.setProperty(existing, "label", name);
            if (existing !== destination) pcs.move(existing, destination, 1);
        } else {
            const focusFirst = !pcs.count && pcsPage.activeFocus && !modalOpen && route === "pcs";
            pcs.insert(destination, {endpoint: ep, label: name, status: "checking", identity: ""});
            if (focusFirst) Qt.callLater(function() {
                if (pcsPage.activeFocus && pcsPage.addingPc && !modalOpen && !task && route === "pcs") {
                    pcList.currentIndex = 0;
                    pcsPage.addingPc = false;
                    pcsPage.focusContent();
                }
            });
        }
    }
    function selectHost(ep) {
        if (task) return;
        pcsPage.selectEndpoint(ep);
        if (demoSelected === (ep === demoKey) && (demoSelected || endpoint === ep)) return;
        gameSearch.clear();
        launchSnapshot = {};
        demoSelected = ep === demoKey;
        pendingActivation = "";
        pendingRestore = "";
        note = "";
        loading = true;
        hostName = "";
        catalog = [];
        directId = "";
        apps.clear();
        recent.clear();
        artwork.reset("", "");
        libraryState = "";
        endpoint = demoSelected ? "" : ep;
        libraryGone = false;
        pcStatus = "checking";
        for (let i = 0; i < pcs.count; i++)
            if (pcs.get(i).endpoint === ep)
                pcStatus = pcs.get(i).status;
        pcInfo = endpoint ? backend.lastInfo(endpoint) : {};
        restoreStreamSettings();
        loading = false;
    }
    function restoreStreamSettings() {
        mono.checked = backend.preference(endpoint, "grayscale");
        graph.checked = backend.preference(endpoint, "overlay");
        videoSettings.restore(backend.vrr(endpoint));
        restoreVideoProfile(endpoint);
    }
    function restoreVideoProfile(ep) {
        const wasLoading = loading;
        loading = true;
        let profile = backend.videoProfile(ep), codec = profile.codec || "";
        let i = formats.indexOfValue(codec.replace(/-444$/, "").replace(/10$/, ""));
        chroma.checked = i > 0 && codec.endsWith("-444");
        formats.currentIndex = i < 0 ? 0 : i;
        pace.value = Number.isInteger(profile.pace) && profile.pace >= 0 && profile.pace <= 9999 ? profile.pace : 0;
        pq.checked = profile.hdr === true;
        rate.unlocked = profile.unlocked === true;
        inputs.restore(profile.input || {});
        presentRows.restore(profile);
        decodeChoice.currentIndex = Math.max(0, decodeChoice.indexOfValue(profile.decoder || "auto"));
        modeRows.restore(profile.width, profile.height, profile.fps, profile.fpsPreset);
        rate.restore(profile.kbps);
        channels.currentIndex = Math.max(0, [2, 6, 8].indexOf(profile.channels));
        muteHost.checked = profile.muteHost !== false;
        muteInactive.checked = profile.muteInactive === true;
        optimize.checked = profile.optimize !== false;
        stats.checked = profile.stats === true;
        tracing = profile.tracing === true;
        loading = wasLoading;
    }
    function calibrationHosts() {
        let eligible = [];
        for (let i = 0; i < pcs.count; ++i) {
            const pc = pcs.get(i);
            const id = pc.status === "paired" ? pc.identity : "";
            if (id)
                eligible.push({endpoint: pc.endpoint, identity: id, label: pc.label + " · " + pc.endpoint});
        }
        if (pcStatus === "paired" && hostName && endpoint && !eligible.some(pc => pc.endpoint === endpoint)) {
            const id = backend.libraryIdentity();
            if (id)
                eligible.push({endpoint: endpoint, identity: id, label: hostName + " · " + endpoint});
        }
        return eligible;
    }
    readonly property string requestedCodec: formats.currentValue ? formats.currentValue + (pq.enabled && pq.checked ? "10" : "") + (chroma.checked ? "-444" : "") : ""
    function saveVideo() {
        if (!loading)
            backend.saveVideo(endpoint, {
                input: inputs.snapshot(),
                channels: [2, 6, 8][channels.currentIndex],
                muteHost: muteHost.checked,
                muteInactive: muteInactive.checked,
                optimize: optimize.checked,
                decoder: decodeChoice.currentValue || "auto",
                display: presentRows.savedMode,
                vsync: presentRows.vsync,
                ultraLowLatency: presentRows.ultraLowLatency,
                pacing: presentRows.pacing,
                stats: stats.checked,
                tracing: tracing,
                width: modeRows.streamWidth,
                height: modeRows.streamHeight,
                fps: modeRows.fps,
                fpsPreset: modeRows.fpsPreset,
                codec: win.requestedCodec,
                hdr: pq.checked,
                pace: pace.value,
                kbps: rate.manualKbps,
                unlocked: rate.unlocked
            });
    }
    function run(cmd, args) {
        if (task || !endpoint)
            return false;
        task = cmd;
        if (backend.run(cmd, endpoint, args))
            return true;
        task = "";
        note = qsTr("The client could not start this request.");
        return false;
    }
    function browse(ep, restore, includeHidden, launchDirect = true) {
        if (task || !ep)
            return;
        if (ep === demoKey) {
            if (!launcherPreferences.testMode || cli.active) return;
            selectHost(ep);
            loading = true;
            apps.clear(); recent.clear(); recentActive = false;
            hostName = qsTr("Demo PC");
            apps.append({appid: "test-stream", name: qsTr("Test Stream"), running: false, hidden: false, boxart: ""});
            shelf.currentIndex = 0;
            route = "library";
            loading = false;
            Qt.callLater(focusPage);
            return;
        }
        gameSearch.clear();
        restoring = restore === true;
        allApps = includeHidden === true;
        allowDirectLaunch = launchDirect && !restoring && !allApps;
        selectHost(ep);
        loading = true;
        hostName = "";
        catalog = [];
        directId = "";
        apps.clear();
        recent.clear();
        artwork.reset("", "");
        libraryState = qsTr("Loading games…");
        note = "";
        route = restoring ? "pcs" : "library";
        if (!run(restoring ? "restore-library" : "ui-library-v3", [])) {
            loading = false;
            libraryState = qsTr("Games unavailable");
            if (!cli.active) Qt.callLater(focusPage);
            if (cli.active)
                cli.libraryFinished(false, false, [], note);
        }
    }
    function openBuiltInSettings(section) {
        navigate("settings");
        category = section === "plugins" ? 8 : 7;
        stepCategory(0);
        if (section === "plugins") Qt.callLater(function() {
            if (pluginRows.visible && !modalOpen && !task) pluginRows.openBrowser();
        });
    }
    function navigate(to) {
        if (task || modalOpen)
            return;
        pendingActivation = "";
        pendingRestore = "";
        if (hosted && to === "pcs") {
            quitDialog.open();
            return;
        }
        if (hosted && (to === "library" || to === "home") &&
                (route === "settings" || !Object.keys(launchSnapshot).length)) {
            // Recheck launch providers after changing plugins or losing a snapshot.
            browse(cliRequest.serviceEndpoint, false, allApps, false);
            return;
        }
        if (to === "pcs") gameSearch.clear();
        if (to === "settings" && route !== to)
            previous = route;
        route = to === "home" ? (hosted || hostName ? "library" : "pcs") : to;
        Qt.callLater(focusPage);
    }
    function focusPage() {
        if (modalOpen || task)
            return;
        if (route === "pcs")
            pcsPage.focusContent();
        else if (route === "settings")
            stepCategory(0);
        else if (apps.count)
            browser.focusContent();
        else
            (recover.visible ? recover : choose).forceActiveFocus();
    }
    function stepPc(index, delta) {
        pendingActivation = "";
        const next = Math.max(0, Math.min(pcs.count, index + delta));
        if (next === pcs.count) {
            pcsPage.addingPc = true;
            pcList.positionViewAtEnd();
            pcList.footerItem.forceActiveFocus();
        }
        else {
            pcsPage.addingPc = false;
            pcList.currentIndex = next;
            pcList.positionViewAtIndex(next, ListView.Contain);
            pcList.forceLayout();
            if (pcList.currentItem) pcList.currentItem.forceActiveFocus();
        }
    }
    function cycle(delta) {
        const order = launcherLayout ? Array.from(hostName ? launcherLayout.attached : launcherLayout.detached)
                                     : (hostName ? [1, 2, 0] : [0, 2]);
        const pages = (hosted ? sectionOrder : order).map(id => ["pcs", "home", "settings"][id]);
        const index = route === "library" ? pages.indexOf("home") : pages.indexOf(route);
        navigate(pages[(Math.max(0, index) + delta + pages.length) % pages.length]);
    }
    function back() {
        if (route === "library" && (gameSearch.activeFocus || gameSearch.text)) {
            libraryPage.clearSearch();
            return;
        }
        if (route === "settings" && settingsPage.searching) {
            settingsPage.clearSearch();
            return;
        }
        if (route === "settings" && (settingsRows.activeFocus || settingsPage.foldPluginRail)) {
            if (category === 8 && settingsRows.activeFocus && pluginRows.handleBack()) return;
            stepCategory(0);
            return;
        }
        if (route === "pcs")
            quitDialog.open();
        else
            navigate(route === "settings" ? previous : "pcs");
    }
    function editField(field, numeric) {
        Keyboard.openFor(field, win, numeric, null);
    }
    function focusNavigation() {
        sectionButtons.itemAt(sectionOrder.indexOf(route === "settings" ? 2 : route === "pcs" ? 0 : 1)).forceActiveFocus();
    }
    function footerConfirm() {
        if (notice.focusWithin) notice.confirm();
        else if (findPcs.activeFocus) scan();
        else if (fullscreen.activeFocus) toggleFullscreen();
        else if (header.focusWithin) {
            for (let i = 0; i < sectionButtons.count; ++i) {
                const button = sectionButtons.itemAt(i);
                if (button.activeFocus) { button.clicked(); break; }
            }
        } else if (route === "pcs") pcsPage.primaryAction();
        else if (route === "library") libraryPage.primaryAction();
        else if (settingsRows.activeFocus) confirmSetting();
        else enterRows();
    }
    function showSettingHelp() {
        if (settingsPage.activeRow && settingsPage.activeRow.settingsHelp)
            settingsPage.showHelp(settingsPage.activeRow);
    }
    function toggleFullscreen() {
        windowMode.toggle();
    }
    function ullmRateWarning(fps, hz, requested, resume, active) {
        const session = resume ? qsTr("Resuming at %1 FPS on a %2 Hz display.").arg(fps).arg(hz)
                               : qsTr("Streaming at %1 FPS on a %2 Hz display.").arg(fps).arg(hz);
        const reason = active ? qsTr("VRR stays on. Ultra Low Latency requires a frame rate below the refresh rate.")
                              : qsTr("VRR and Ultra Low Latency are off. To use both, stay below the refresh rate.");
        const rate = modeRows.protectedRate(hz);
        let advice = "";
        if (resume && requested < hz && modeRows.validRate(requested))
            advice = qsTr("Start a new session to use your selected %1 FPS.").arg(requested);
        else if (modeRows.validRate(rate))
            advice = resume ? qsTr("Select %1 FPS and start a new session.").arg(rate)
                            : qsTr("Try %1 FPS.").arg(rate);
        return [session, reason, advice].filter(Boolean).join(" ");
    }
    function play(id, choice = "") {
        let row = apps.indexOfApp(id);
        if (task || row < 0)
            return false;
        if (repairSettings.saving) {
            note = qsTr("FSR Frame Smoothing is still saving. Start the stream once it finishes.");
            return false;
        }
        const presentation = Qt.platform.os === "linux" ? presentRows.sdlPresentation : "--presentation=" + presentRows.request;
        const videoArgs = [presentation, "--vrr=" + videoSettings.request, "--decoder=" + (decodeChoice.currentValue || "auto")];
        if (demoSelected) {
            if (id !== "test-stream" || !launcherPreferences.testMode) return false;
            const args = Qt.platform.os === "windows" || Qt.platform.os === "linux" ? videoArgs : [];
            if (presentRows.requestUltraLowLatency && ["windows", "linux"].includes(Qt.platform.os)) args.push("--ultra-low-latency");
            if (stats.checked) args.push("--stats");
            task = "demo-video";
            if (!backend.run(task, "", args)) {
                task = "";
                note = qsTr("Could not start the local viewer.");
                return false;
            }
            launcherVisibility = visibility;
            sessionHidden = true;
            hide();
            return true;
        }
        const plan = launchModel.prepare(choice, id);
        if (plan.error) {
            note = plan.error;
            return false;
        }
        // A provider can contribute a Running badge without changing whether
        // the standard protocol should launch or resume this title.
        const resume = catalog.some(game => game.appid === id && game.running);
        let args = [id, plan.replace || (resume ? "--resume" : "--launch"),
            "--mode=" + modeRows.streamWidth + "x" + modeRows.streamHeight + "x" + modeRows.fps,
            "--bitrate=" + rate.value, ...videoArgs];
        if (Qt.platform.os === "linux" && win.screen) {
            if (win.screen.name) args.push("--display-name=" + win.screen.name);
            args.push("--display-origin=" + win.screen.virtualX + "," + win.screen.virtualY);
        }
        if (Qt.platform.os === "linux" && repairSettings.available)
            args.push("--repair-tolerance-us=" + repairSettings.toleranceUs);
        if (plan.append) args.push(plan.append);
        if (hosted)
            args = args.map(arg => arg.replace(/^--presentation=windowed,/, "--presentation=borderless,"));
        if (presentRows.requestUltraLowLatency && ["windows", "linux"].includes(Qt.platform.os))
            args.push("--ultra-low-latency");
        if (rate.pyro && pace.value)
            args.push("--packet-pace=" + pace.value);
        args.push("--desktop=" + inputs.desktop, "--pad=" + inputs.pad);
        if (stats.checked)
            args.push("--stats");
        args.push("--channels=" + [2, 6, 8][channels.currentIndex]);
        if (!muteHost.checked)
            args.push("--host-speakers");
        if (muteInactive.checked)
            args.push("--mute-inactive");
        if (optimize.checked)
            args.push("--optimize");
        if (tracing && (Qt.platform.os === "windows" || Qt.platform.os === "linux") && backend.diagnosticsDir())
            args.push("--trace-dir=" + backend.diagnosticsDir());
        if (formats.currentIndex > 0 && !(Qt.platform.os === "linux" && win.requestedCodec === "h264"))
            args.push("--profile=" + win.requestedCodec + (pq.enabled && pq.checked ? "-hdr" : ""));
        if (mono.checked)
            args.push("--grayscale");
        if (graph.checked)
            args.push("--overlay");
        note = qsTr("Starting %1…   ·   Disconnect: Ctrl+Alt+Shift+Q or Start+Select+LB+RB").arg(apps.get(row).name);
        segue.quitting = false;
        segue.appName = apps.get(row).name;
        segue.appId = id;
        segue.warnings = [];
        segue.stage = plan.stage || qsTr("Checking the authenticated host and preparing playback…");
        segue.cover = apps.get(row).boxart || "";
        segue.stopping = false;
        if (!run("stream", args))
            return false;
        segue.open();
        return true;
    }
    function showDetails(id) {
        if (apps.indexOfApp(id) >= 0) {
            detailId = id;
            details.open();
        }
    }
    function confirmHostQuit(id) {
        if (!id || task) return;
        const game = catalog.find(entry => entry.appid === id);
        // Capture the exact target at confirmation time, not the focused row
        // or a replacement session that may appear while the dialog is open.
        const activity = launchModel.activity;
        quitHostSession.action = activity?.appId === id ? activity : null;
        quitHostSession.appId = id;
        quitHostSession.appName = game ? game.name : "";
        quitHostSession.open();
    }
    function quitHost(id, action) {
        if (task || !id) return false;
        const game = catalog.find(entry => entry.appid === id);
        segue.quitting = true;
        segue.appId = id;
        segue.appName = game ? game.name : "";
        segue.cover = game ? game.boxart : "";
        segue.warnings = [];
        segue.stopping = false;
        segue.stage = game ? qsTr("Quitting %1…").arg(game.name) : qsTr("Quitting host game…");
        note = "";
        if (!run("ui-quit-session-v1", action ? [id, action.provider, action.generation] : [id])) return false;
        segue.open();
        return true;
    }
    function refreshLibrary() {
        noteBeforeLibraryRefresh = note;
        if (!run("refresh-library", [])) {
            note = noteBeforeLibraryRefresh || qsTr("Could not refresh the host game status.");
            focusPage();
        }
    }
    function rebuild(selected, recentSelected) {
        loading = true;
        const visibleGames = apps.project(catalog, backend.hiddenApps(), directId, allApps, launchModel.activity?.appId);
        apps.sync(visibleGames);
        browser.filterGames();
        shelf.restoreSelection(selected);
        updateRecent(recentSelected === undefined ? selected : recentSelected, visibleGames);
        loading = false;
    }
    function updateRecent(selected, visibleGames) {
        const byId = new Map(visibleGames.map(game => [game.appid, game]));
        recent.sync(backend.recentIds().map(id => byId.get(id)).filter(game => !!game));
        recentShelf.restoreSelection(selected);
    }
    function remember(view, pointerSelection) {
        if (!demoSelected && !loading && hostName && view.showCurrent && (view.activeFocus || pointerSelection) && view.currentApp().appid)
            backend.selectApp(view.currentApp().appid);
    }
    function smokeShelf() {
        route = "library";
        apps.append({
            appid: "4294967294",
            name: "Fixture",
            running: false,
            hidden: false,
            boxart: ""
        });
        shelf.currentIndex = 0;
        return shelf.currentApp().appid === "4294967294" && shelf.enabled;
    }
    CliEntry {
        id: cli
        objectName: "cliEntry"
        anchors.fill: parent
        request: win.cliRequest
        endpointValidator: ep => backend.validEndpoint(ep)
        onHostChosen: (command, endpoint) => {
            if (command === "pair") {
                win.selectHost(endpoint);
                pairing.open();
            } else
                win.browse(endpoint, false, true);
        }
        onQuitChosen: appId => win.confirmHostQuit(appId)
        onGameChosen: appId => {
            if (!win.play(appId))
                cli.showResult(false, win.note || qsTr("Could not start playback."));
        }
        onFinished: code => Qt.exit(code)
    }
    Component.onCompleted: {
        showLauncher()
        pageFade.ready = true;
        if (hosted) {
            browse(cliRequest.serviceEndpoint, false, false, false);
            return;
        }
        let saved = backend.savedPcs();
        if (cli.active) {
            Qt.callLater(function () {
                cli.begin(saved);
                if (cli.searching)
                    win.scan();
            });
            return;
        }
        syncDemoPc();
        for (let ep in saved)
            candidate(ep, saved[ep]);
        let ep = backend.savedHost();
        if (ep) {
            candidate(ep, ep);
            selectHost(ep);
        } else {
            restoreStreamSettings();
        }
        if (autoDiscover)
            scan();
        if (!ep && pcs.count) pcsPage.selectEndpoint(pcs.get(0).endpoint);
        pcsPage.focusContent();
        let remembered = backend.rememberedLibrary();
        if (remembered) {
            candidate(remembered, remembered);
            selectHost(remembered);
            pendingRestore = remembered;
            backend.checkAddress(remembered);
        }
    }
    onClosing: function (event) {
        if (!allowClose) {
            event.accepted = false;
            if (cli.active) {
                if (task === "stream")
                    segue.stop();
                else if (task === "pair")
                    backend.cancelPair();
                else if (cli.phase === "pair")
                    pairing.reject();
                else
                    cli.dismiss();
            } else if (task)
                note = qsTr("Finish the current operation before exiting.");
            else if (!modalOpen)
                quitDialog.open();
        }
    }
    Shortcut {
        sequence: "F11"
        enabled: !win.modalOpen && !win.task
        onActivated: win.toggleFullscreen()
    }
    Shortcut {
        sequence: "PgUp"
        enabled: !win.modalOpen && !win.task
        onActivated: win.cycle(-1)
    }
    Shortcut {
        sequence: "PgDown"
        enabled: !win.modalOpen && !win.task
        onActivated: win.cycle(1)
    }
    Shortcut {
        sequence: "Esc"
        enabled: !win.modalOpen && !win.task
        onActivated: win.back()
    }
    ListModel {
        id: pcs
        function contains(ep) {
            for (let i = 0; i < count; ++i)
                if (get(i).endpoint === ep) return true;
            return false;
        }
    }
    GameList { id: apps }
    GameList { id: recent }
    Connections {
        target: discovery
        function onCandidate(endpoint, name) {
            if (cli.active)
                cli.candidate(endpoint, name);
            else
                win.candidate(endpoint, name);
        }
        function onFinished() {
            win.scanning = false;
            win.scanned = true;
            cli.scanComplete = true;
        }
    }
    Connections {
        target: artwork
        function onReady(id, url) {
            if ((win.task === "stream" || win.task === "ui-quit-session-v1") && segue.appId === id)
                segue.cover = url;
            browser.updateArtwork(id, url);
            for (let model of [apps, recent]) {
                let i = model.indexOfApp(id);
                if (i >= 0)
                    model.setProperty(i, "boxart", url);
            }
            for (let game of win.catalog)
                if (game.appid === id)
                    game.boxart = url;
        }
    }
    Connections {
        target: backend
        function onAvailability(ep, state, id) {
            for (let i = 0; i < pcs.count; i++)
                if (pcs.get(i).endpoint === ep) {
                    pcs.setProperty(i, "status", state);
                    pcs.setProperty(i, "identity", id);
                }
            // If a background check owned the poller when the user clicked,
            // give the selected tile the next slot instead of waiting a tick.
            if (win.pendingActivation && ep !== win.pendingActivation && !win.task)
                backend.checkAddress(win.pendingActivation);
            if (ep !== win.endpoint || win.task)
                return;
            win.pcStatus = state;
            if (win.pendingActivation === ep) {
                win.pendingActivation = "";
                if (win.route !== "pcs" || win.modalOpen) return;
                // Never wake a PC or start pairing against a previously known but
                // unverifiable host as a side effect of an address check.
                if (state === "unavailable") win.note = qsTr("Could not reach %1. Check the address and port.").arg(ep);
                else if (state === "unverified") win.note = qsTr("Could not verify this PC. Confirm its identity before pairing again.");
                else win.activatePc(ep);
                return;
            }
            if (win.pendingRestore === ep) {
                win.pendingRestore = "";
                if (state === "paired" && win.route === "pcs" && !win.modalOpen)
                    win.browse(ep, true);
                return;
            }
            if (win.hostName && (state !== "paired" || id !== backend.libraryIdentity())) {
                win.libraryGone = true;
                win.dropUnavailable();
            }
        }
        function onExported(ok, result) {
            win.exporting = false;
            win.exportNote = ok ? qsTr("Exported: %1").arg(result) : qsTr("Export failed: %1").arg(result);
        }
        function onPairingQr(modules, side) {
            if (win.task === "pair" && pairing.pin && !pairing.cancelling) {
                pairing.qrSide = side;
                pairing.qr = modules;
                qrExpiry.restart();
            }
        }
        function onPairingPin(pin) {
            if (win.task === "pair" && !pairing.cancelling) {
                pairing.pin = pin;
                win.note = qsTr("Waiting for host approval…");
            }
        }
        function onMessage(text) {
            win.note = text;
        }
        function onSnapshot(name, games, selected) {
            const refresh = win.task === "refresh-library";
            const previous = new Map(refresh ? win.catalog.map(game => [game.appid, game]) : []);
            win.route = "library";
            win.pcStatus = "paired";
            // Authenticated library data supersedes the last discovery reply.
            for (let i = 0; i < pcs.count; ++i) {
                if (pcs.get(i).endpoint !== win.endpoint) continue;
                pcs.setProperty(i, "status", "paired");
                pcs.setProperty(i, "identity", backend.libraryIdentity());
            }
            win.libraryGone = false;
            win.hostName = name || win.endpoint;
            if (!refresh) artwork.reset(win.endpoint, backend.libraryIdentity());
            artwork.setRevisions(games);
            win.pcInfo = backend.lastInfo(win.endpoint);
            win.launchSnapshot = backend.launchOptions ? backend.launchOptions() : {};
            if (!refresh && win.launchModel.message) win.note = win.launchModel.message;
            win.catalog = games.map(game => {
                const old = previous.get(game.appid);
                const kept = old && old.artworkRevision === game.artworkRevision && old.boxart;
                return Object.assign({}, game, {boxart: kept || artwork.cached(game.appid) || game.boxart || ""});
            });
            win.directId = backend.directApp();
            win.rebuild(refresh ? shelf.selectedAppId : selected,
                        refresh ? recentShelf.selectedAppId : selected);
            for (const game of win.catalog)
                if (!game.boxart) artwork.queue(game.appid);
            if (!refresh)
                win.recentActive = apps.count > 1 && recent.count > 0 && (!selected || recent.indexOfApp(selected) >= 0);
        }
        function onLaunchWarning(code) {
            if (win.task !== "stream" || segue.stopping) return;
            const rate = /^ullm-rate (\d{1,4}) (\d{1,4}) (\d{1,4}) ([01]) ([01])$/.exec(code);
            const text = rate ? win.ullmRateWarning(Number(rate[1]), Number(rate[2]), Number(rate[3]), rate[4] === "1", rate[5] === "1")
                : ({ "vrr": qsTr("VRR is unavailable for this session. Standard presentation will be used."),
                "vrr-fixed-ullm": qsTr("VRR is unavailable for this session. Using fixed refresh with Ultra Low Latency."),
                "ultra-low-latency-vrr": qsTr("VRR is active. Scheduled Ultra Low Latency is unavailable on this presentation path."),
                "ultra-low-latency": qsTr("Ultra Low Latency is unavailable on this display or presentation path. Normal presentation will be used."),
                "absolute-mouse": qsTr("Remote desktop mouse mode may cause problems in games."),
                "software": qsTr("Software decoding may cause poor streaming performance."),
                "host-audio": qsTr("Local audio could not open. Sound will play on the host for this session.") })[code];
            if (text && !segue.warnings.includes(text)) segue.warnings = segue.warnings.concat(text);
        }
        function onStageChanged(stage) {
            if (!segue.stopping)
                segue.stage = stage;
        }
        function onStreamConnected() {
            segue.close();
            win.launcherVisibility = win.visibility;
            win.sessionHidden = true;
            win.hide();
        }
        function onDone(ok) {
            let cmd = win.task;
            win.task = "";
            if (cmd === "ui-library-v3" || cmd === "restore-library") {
                win.loading = false;
                win.libraryState = !ok ? qsTr("Games unavailable") : apps.count ? "" : qsTr("No games available");
                if (!ok && win.hosted && !win.note)
                    win.note = qsTr("Check the host’s launch options and your client’s app permissions, then reopen Tsuki from Amaterasu.");
                if (cli.active) {
                    cli.libraryFinished(ok, backend.idleLibrary(), win.catalog, win.note, win.launchModel.quitAppId);
                    return;
                }
                win.focusPage();
                if (ok && !win.launchModel.suppressAutomatic && win.allowDirectLaunch && win.directId && backend.idleLibrary())
                    win.play(win.directId);
            }
            if (cmd === "refresh-library") {
                if (ok) {
                    win.note = win.noteBeforeLibraryRefresh;
                    win.libraryState = apps.count ? "" : qsTr("No games available");
                } else {
                    const hadActivity = !!win.launchModel.activity;
                    win.launchSnapshot = win.launchModel.withdrawn;
                    if (hadActivity) win.rebuild(shelf.selectedAppId, recentShelf.selectedAppId);
                    const status = qsTr("Could not refresh the host game status.");
                    if (win.noteBeforeLibraryRefresh)
                        win.note = win.noteBeforeLibraryRefresh + " " + status;
                    else if (!win.note)
                        win.note = status;
                }
                win.focusPage();
            }
            if (cmd === "ui-quit-session-v1") {
                segue.close();
                if (cli.active)
                    cli.showResult(ok, ok ? qsTr("Host confirmed quit.") : win.note || qsTr("Could not quit the host game."));
                else
                    win.refreshLibrary();
            }
            if (cmd === "sleep" && ok) {
                win.route = "pcs";
                win.hostName = "";
                apps.clear();
                recent.clear();
                win.catalog = [];
                artwork.reset("", "");
                win.focusPage();
            }
            if (cmd === "pair") {
                if (cli.active) {
                    pairing.close();
                    cli.showResult(ok, ok ? qsTr("Paired host verified and profile saved.") : (win.note || qsTr("Pairing failed.")));
                    return;
                }
                pairing.pin = "";
                if (ok || pairing.cancelling) pairing.close();
                else pairing.failure = win.note || qsTr("Pairing failed.");
                if (ok) win.browse(win.endpoint);
            }
            if (cmd === "demo-video") {
                win.visibility = win.launcherVisibility;
                win.sessionHidden = false;
                win.requestActivate();
                windowMode.resume();
                win.focusPage();
                if (ok) win.note = qsTr("Local test stream ended.");
                return;
            }
            if (cmd === "stream") {
                segue.close();
                if (!win.hosted && !cli.active && ok && backend.exitingViewer()) {
                    win.allowClose = true;
                    win.close();
                    return;
                }
                if (cli.active && ok && backend.viewerConnected()) {
                    cli.viewerFinished(true, true, "");
                    return;
                }
                if (win.sessionHidden) {
                    win.visibility = win.launcherVisibility;
                    win.requestActivate();
                    win.sessionHidden = false;
                }
                windowMode.resume();
                if (cli.active) {
                    cli.viewerFinished(ok, false, win.note);
                    return;
                }
                if (ok)
                    win.note = win.hosted ? "" : qsTr("Viewer closed. No host quit was requested.");
                win.refreshLibrary();
            }
        }
    }
    ColumnLayout {
        Keys.onPressed: function(event) {
            if (win.modalOpen || win.task) return;
            if (event.key === Qt.Key_Back) {
                win.back();
                event.accepted = true;
            } else if (event.key === Qt.Key_Delete && !gameSearch.activeFocus && win.route === "library" && win.quitAppId) {
                win.confirmHostQuit(win.quitAppId);
                event.accepted = true;
            }
        }
        Keys.onMenuPressed: function(event) {
            if (win.modalOpen || win.task) { event.accepted = false; return; }
            if (settingsRows.activeFocus) {
                win.showSettingHelp();
            } else win.navigate("settings");
        }
        visible: !cli.active
        anchors.fill: parent
        spacing: 0
        Item {
            id: header
            Keys.onUpPressed: notice.focusDismiss()
            readonly property bool focusWithin: PopupFocus.contains(sectionBar, win.activeFocusItem) || fullscreen.activeFocus
            readonly property bool hasLibrary: win.hosted || !!win.hostName || win.route === "library"
            readonly property bool narrow: width < Style.px(gameSearch.visible ? 1290 : 1010, win)
            Layout.fillWidth: true
            Layout.preferredHeight: Style.px(72, win)
            z: 2
            enabled: !win.task
            function step(index, delta, reason = Qt.OtherFocusReason) {
                let next = index + delta;
                if (win.sectionOrder[next] === 1 && !hasLibrary) next += delta;
                if (next < 0 || next === sectionButtons.count) fullscreen.forceActiveFocus(reason);
                else sectionButtons.itemAt(next).forceActiveFocus(reason);
            }
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Style.gutter(win)
                anchors.rightMargin: anchors.leftMargin
                spacing: Style.px(12, win)
                LauncherMark {
                    size: Style.px(32, win)
                }
                ConsoleText {
                    visible: (!gameSearch.visible || win.width >= 760)
                    text: "Tsuki"
                    font.family: TsukiTheme.displayFace
                    font.pixelSize: Style.typePx(30, win)
                    font.weight: Font.DemiBold
                    Layout.rightMargin: Style.px(header.narrow ? 16 : 42, win)
                }
                Row {
                    id: sectionBar
                    spacing: Style.px(header.narrow ? 2 : 10, win)
                    Repeater {
                        id: sectionButtons
                        model: win.sectionOrder
                        ConsoleButton {
                            required property int index
                            required property int modelData
                            objectName: ["pcsTab", "libraryTab", "settingsTab"][modelData]
                            text: [qsTr("PCs"), qsTr("Library"), qsTr("Settings")][modelData]
                            height: Style.px(48, win)
                            width: Math.min(implicitWidth, Math.floor((header.width - Style.px(header.narrow ? 218 : 480, win)) / 3))
                            leftPadding: Style.px(header.narrow ? 15 : 22, win)
                            rightPadding: leftPadding
                            iconName: ""
                            id: sectionTab
                            textOnly: true
                            font.weight: Font.DemiBold
                            background: Rectangle {
                                color: "transparent"
                                radius: TsukiTheme.radius
                                border.width: sectionTab.focusVisible ? 2 : 0
                                border.color: TsukiTheme.focus
                                SectionUnderline {
                                    visible: sectionTab.selected || (sectionTab.hovered && sectionTab.enabled)
                                    height: Style.px(4, win)
                                }
                            }
                            enabled: modelData !== 1 || header.hasLibrary
                            selected: win.route === ["pcs", "library", "settings"][modelData]
                            Accessible.selected: selected
                            Accessible.description: modelData === 1 && !header.hasLibrary ? qsTr("Open a PC to view its games.") : ""
                            onClicked: win.navigate(["pcs", "home", "settings"][modelData])
                            Keys.onUpPressed: fullscreen.forceActiveFocus()
                            Keys.onDownPressed: win.focusPage()
                            Keys.onLeftPressed: header.step(index, -1)
                            Keys.onRightPressed: header.step(index, 1)
                        }
                    }
                }
                Item {
                    Layout.fillWidth: true
                }
                LauncherSearch {
                    id: gameSearch
                    objectName: "gameSearch"
                    visible: win.route === "library" && (apps.count > 1 || !!text) && !details.visible
                    Layout.preferredWidth: Math.min(Style.px(385, win), header.width * 0.28)
                    Layout.minimumWidth: Style.px(170, win)
                    placeholderText: qsTr("Search games")
                    showShortcut: LauncherNavigation.inputMethod !== "controller"
                    onResetRequested: libraryPage.clearSearch()
                    Keys.onUpPressed: win.focusNavigation()
                    Keys.onDownPressed: browser.focusContent()
                    Keys.onReturnPressed: libraryPage.primaryAction()
                    Keys.onEnterPressed: libraryPage.primaryAction()
                    Shortcut {
                        sequences: [StandardKey.Find]
                        enabled: gameSearch.visible && !win.modalOpen && !win.task
                        onActivated: { gameSearch.forceActiveFocus(); gameSearch.selectAll(); }
                    }
                }
                FullscreenButton {
                    id: fullscreen
                    objectName: "launcherFullscreen"
                    fullscreen: windowMode.fullscreen
                    onClicked: win.toggleFullscreen()
                    Keys.onLeftPressed: header.step(sectionButtons.count, -1)
                    Keys.onRightPressed: header.step(-1, 1)
                    Keys.onDownPressed: if (findPcs.visible && findPcs.enabled) findPcs.forceActiveFocus(); else win.focusPage()
                }
            }
        }
        FocusScope {
            id: pcsPage
            objectName: "pcsPage"
            Keys.onDownPressed: notice.focusDismiss()
            visible: win.route === "pcs"
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            enabled: !win.task
            readonly property int margin: Style.gutter(win)
            readonly property bool empty: pcs.count === 0
            readonly property bool tight: height < Style.px(570, win)
            readonly property bool shortView: height < Style.px(460, win)
            readonly property int columns: Math.min(6, Math.max(2, Math.floor((width - 2 * margin + pcList.spacing) / (win.compactDesktop ? 241 : Style.px(278, win)))))
            readonly property int cardWidth: Math.floor((width - 2 * margin + pcList.spacing) / columns) - pcList.spacing
            readonly property int cardHeight: Math.min(Math.round(cardWidth * 0.69), Style.px(shortView ? 128 : tight ? 150 : 195, win))
            readonly property int actionHeight: Style.px(58, win)
            readonly property int railY:
                Math.max(Style.px(76, win), Math.round(height * (shortView ? 0.17 : 0.21)))
            readonly property int cardY: empty ? hero.y + hero.height + hero.spacing : railY
            // Pointer selection doesn't take keyboard focus. Remember the visible
            // intent independently so the preview and the action strip always agree.
            property bool addingPc: true
            property bool selectingEndpoint: false
            readonly property var host: pcList.currentIndex >= 0 && pcList.currentIndex < pcs.count ? pcs.get(pcList.currentIndex) : null
            readonly property bool optionsAvailable: !!host && !addingPc
            readonly property bool isDemo: optionsAvailable && host.endpoint === win.demoKey
            readonly property string stateName: optionsAvailable ? host.status : ""
            readonly property bool canWake: stateName === "unavailable" && !!(backend.lastInfo(host.endpoint).canWake || backend.lastInfo(host.endpoint).mac)
            readonly property bool pending: optionsAvailable && win.pendingActivation === host.endpoint
            readonly property string primaryVerb: !optionsAvailable ? qsTr("Add PC") :
                pending ? qsTr("Checking…") : stateName === "checking" ? qsTr("Check PC") :
                stateName === "unsupported" ? qsTr("PC status") :
                stateName === "unavailable" ? (canWake ? qsTr("Wake PC") : qsTr("Retry")) :
                stateName === "candidate" || stateName === "unverified" ? qsTr("Pair") : qsTr("Open")
            readonly property string description: !optionsAvailable ?
                (empty ? qsTr("Start the streaming host on your gaming PC. Find it on this network or enter its IP address.") :
                         qsTr("Enter the address of your gaming PC.")) :
                isDemo ? qsTr("Play a 10-second local video test without connecting to a host.") :
                stateName === "unavailable" ? (canWake ? qsTr("Send a wake request to this PC.") :
                    qsTr("Make sure the PC and streaming host are on.")) :
                stateName === "candidate" ? qsTr("Pair with this PC to see its games.") :
                stateName === "unverified" ? qsTr("Check the PC’s identity before pairing again.") :
                stateName === "unsupported" ? qsTr("This PC does not advertise a supported video format.") : ""
            function selectEndpoint(ep) {
                for (let i = 0; ep && i < pcs.count; ++i) {
                    if (pcs.get(i).endpoint === ep) {
                        const keepAddFocus = LauncherNavigation.pointer && pcList.footerItem && pcList.footerItem.activeFocus;
                        selectingEndpoint = true;
                        pcList.currentIndex = i;
                        if (keepAddFocus) pcList.footerItem.forceActiveFocus();
                        selectingEndpoint = false;
                        addingPc = false;
                        return;
                    }
                }
                addingPc = true;
            }
            function primaryAction() {
                if (!enabled || !visible || win.modalOpen) return;
                if (!optionsAvailable) address.open();
                else if (stateName === "unsupported") {
                    win.selectHost(host.endpoint);
                    win.note = qsTr("Checking PC status…");
                    win.run("probe", []);
                } else if (!pending && stateName === "unavailable" && !canWake) win.checkPc(host.endpoint);
                else if (!pending) win.activatePc(host.endpoint);
            }
            function optionsAction() {
                if (!enabled || !visible || win.modalOpen || !optionsAvailable || host.endpoint === win.demoKey) return;
                win.selectHost(host.endpoint);
                pcActions.open();
            }
            function focusContent() {
                pcList.forceLayout();
                const tile = pcList.currentItem;
                if (optionsAvailable && tile && tile.visible && tile.enabled) tile.forceActiveFocus();
                else if (pcList.footerItem) {
                    addingPc = true;
                    pcList.footerItem.forceActiveFocus();
                }
            }
            Column {
                id: hero
                x: pcsPage.margin
                y: !pcsPage.empty ?
                    (pcsPage.railY + pcsPage.cardHeight) + Style.px(pcsPage.shortView ? 12 : 24, win) :
                    Math.max(0, Math.round(pcsPage.empty ?
                    (parent.height - height - pcsPage.actionHeight - spacing) * 0.44 :
                    (railHeader.y - height) / 2))
                width: pcsPage.empty ? Math.min(parent.width - 96, Style.px(570, win)) : parent.width - 2 * pcsPage.margin
                spacing: Style.px(pcsPage.shortView ? 6 : 12, win)
                Row {
                    visible: pcsPage.optionsAvailable
                    spacing: Style.px(12, win)
                    Rectangle {
                        id: statusDot
                        height: Style.px(11, win); width: height; radius: height / 2
                        anchors.verticalCenter: parent.verticalCenter
                        color: pcList.currentItem ? pcList.currentItem.statusColor : TsukiTheme.caption
                    }
                    ConsoleText {
                        role: "secondary"
                        font.weight: Font.Medium
                        id: statusLabel
                        text: pcsPage.isDemo ? qsTr("Local test") : win.statusLabel(pcsPage.stateName)
                        color: pcList.currentItem ? pcList.currentItem.statusColor : TsukiTheme.caption
                    }
                    ConsoleText {
                        visible: pcsPage.optionsAvailable && !pcsPage.isDemo && pcsPage.host.label !== pcsPage.host.endpoint && (win.width > 760 || pcsPage.stateName === "paired")
                        role: "secondary"
                        width: Math.max(0, hero.width - statusLabel.width - statusDot.width - 2 * parent.spacing)
                        elide: Text.ElideMiddle
                        text: pcsPage.optionsAvailable ? "  ·  " + pcsPage.host.endpoint : ""
                        textFormat: Text.PlainText
                    }
                }
                ConsoleText {
                    objectName: "pcHeroTitle"
                    width: parent.width; role: "display"
                    font.pixelSize: Math.min(Style.typePx(40, win), Math.round(win.width / 16))
                    font.family: TsukiTheme.displayFace
                    font.weight: Font.DemiBold
                    text: pcsPage.optionsAvailable ? pcsPage.host.label : qsTr("Add a PC")
                    textFormat: Text.PlainText; elide: Text.ElideRight
                    Accessible.role: Accessible.Heading
                }
                ConsoleText {
                    objectName: "pcInstructions"
                    visible: !!text
                    width: Math.min(parent.width, Style.px(568, win))
                    text: pcsPage.description
                    color: TsukiTheme.muted
                    wrapMode: Text.Wrap
                    lineHeight: pcsPage.tight ? 1.1 : 1.24
                    role: pcsPage.tight ? "secondary" : "body"
                    maximumLineCount: pcsPage.empty ? 5 : 2
                    elide: Text.ElideRight
                }
                Row {
                    visible: !pcsPage.empty
                    spacing: Style.px(14, win)
                    topPadding: pcsPage.tight ? 0 : Style.px(8, win)
                    ConsoleButton {
                        objectName: "pcPrimary"
                        height: pcsPage.actionHeight
                        primary: true
                        text: pcsPage.stateName === "paired" ? qsTr("Open library") :
                              ["candidate", "unverified"].includes(pcsPage.stateName) ? qsTr("Pair PC") : pcsPage.primaryVerb
                        iconName: !pcsPage.optionsAvailable ? "add" : pcsPage.stateName === "paired" ? "sports_esports" :
                                  pcsPage.stateName === "unavailable" ? "refresh" : "monitor"
                        enabled: !pcsPage.pending
                        focusPolicy: Qt.NoFocus
                        onClicked: pcsPage.primaryAction()
                    }
                    ConsoleButton {
                        objectName: "pcOptionsButton"
                        visible: pcsPage.optionsAvailable && !pcsPage.isDemo
                        height: pcsPage.actionHeight
                        text: qsTr("Options")
                        iconName: "tune"
                        focusPolicy: Qt.NoFocus
                        onClicked: pcsPage.optionsAction()
                    }
                }
            }
            RowLayout {
                id: railHeader
                visible: !pcsPage.empty
                x: pcsPage.margin
                y: pcsPage.railY - height - Style.px(pcsPage.tight ? 8 : 16, win)
                width: parent.width - 2 * x
                height: Style.px(48, win)
                spacing: Style.px(16, win)
                ConsoleText {
                    id: pcHeading
                    text: qsTr("Your PCs")
                    font.family: TsukiTheme.displayFace; font.pixelSize: Style.typePx(23, win)
                }
                RailArrows {
                    view: pcList
                    section: pcHeading.text
                    lastIndex: pcs.count
                    selectedIndex: pcsPage.addingPc ? pcs.count : pcList.currentIndex
                    onStep: delta => win.stepPc(selectedIndex, delta)
                }
                Item { Layout.fillWidth: true; Layout.minimumWidth: findPcs.width; Layout.preferredHeight: parent.height }
            }
            ConsoleButton {
                id: findPcs
                objectName: "findPcs"
                x: pcsPage.empty ? hero.x + (pcList.footerItem ? pcList.footerItem.width : 0) + Style.px(16, win) : parent.width - pcsPage.margin - width
                y: pcsPage.empty ? pcsPage.cardY : railHeader.y
                z: 1
                height: pcsPage.empty ? pcsPage.actionHeight : railHeader.height
                iconName: "refresh"
                text: win.scanning ? qsTr("Searching…") : qsTr("Find PCs")
                enabled: !win.scanning
                focusPolicy: Qt.TabFocus
                Keys.onLeftPressed: pcsPage.focusContent()
                Keys.onUpPressed: fullscreen.forceActiveFocus()
                Keys.onDownPressed: if (pcsPage.empty && notice.visible) notice.focusDismiss(); else pcsPage.focusContent()
                ToolTip.text: qsTr("Search this network for PCs (F5)")
                ToolTip.visible: hovered
                ToolTip.delay: 400
                onClicked: win.scan()
            }
            ConsoleText {
                id: scanResult
                objectName: "scanResult"
                visible: pcsPage.empty && win.scanned && !win.scanning
                x: hero.x; y: pcsPage.cardY + pcsPage.actionHeight + Style.px(20, win)
                width: hero.width
                role: "secondary"; wrapMode: Text.Wrap
                text: qsTr("No PCs found. Check your network or add a PC by address.")
            }
            ListView {
                id: pcList
                objectName: "pcList"
                function revealSelection() {
                    if (!visible || !count || !width) return;
                    forceLayout();
                    if (pcsPage.addingPc) positionViewAtEnd();
                    else if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain);
                }
                onWidthChanged: Qt.callLater(revealSelection)
                onVisibleChanged: if (visible) Qt.callLater(revealSelection)
                y: pcsPage.cardY; width: parent.width; height: pcsPage.empty ? pcsPage.actionHeight : pcsPage.cardHeight
                orientation: ListView.Horizontal
                leftMargin: pcsPage.empty ? hero.x : pcsPage.margin; rightMargin: pcsPage.margin
                spacing: Style.px(20, win)
                boundsBehavior: Flickable.StopAtBounds
                keyNavigationEnabled: false
                clip: true
                model: pcs
                delegate: PcTile {
                    required property int index
                    required property var model
                    width: pcsPage.cardWidth; height: pcList.height
                    text: model.label; hostStatus: model.status
                    landscapeIndex: index % 3
                    selected: pcsPage.optionsAvailable && pcList.currentIndex === index
                    function selectTile() {
                        win.selectHost(model.endpoint);
                    }
                    onClicked: selectTile()
                    onActivateRequested: { selectTile(); pcsPage.primaryAction() }
                    onOptionsRequested: { selectTile(); pcsPage.optionsAction() }
                    onRemoveRequested: if (model.endpoint !== win.demoKey) { selectTile(); deletePc.open() }
                    Keys.onLeftPressed: win.stepPc(index, -1)
                    Keys.onRightPressed: win.stepPc(index, 1)
                    Keys.onUpPressed: win.focusNavigation()
                    onActiveFocusChanged: if (activeFocus && visible && !win.modalOpen && !pcsPage.selectingEndpoint) {
                        pcList.currentIndex = index;
                        pcsPage.addingPc = false;
                        pcList.positionViewAtIndex(index, ListView.Contain);
                    }
                }
                footer: ConsoleButton {
                    id: addPcTile
                    objectName: "addPcTile"
                    // ListView adds spacing between tiles but not before the footer.
                    leftInset: pcsPage.empty ? 0 : pcList.spacing
                    leftPadding: leftInset; rightPadding: 0
                    width: pcsPage.empty ? Style.px(178, win) : pcsPage.cardWidth + leftInset
                    height: pcList.height
                    text: qsTr("Add PC")
                    primary: pcsPage.empty
                    selected: pcsPage.addingPc
                    contentItem: Item {
                        Grid {
                            anchors.centerIn: parent
                            columns: pcsPage.empty ? 2 : 1
                            spacing: Style.px(10, win)
                            horizontalItemAlignment: Grid.AlignHCenter
                            verticalItemAlignment: Grid.AlignVCenter
                            MaterialIcon {
                                name: "add"; size: Style.px(pcsPage.empty ? 26 : 40, win)
                                color: addPcTile.ink
                            }
                            ConsoleText {
                                text: addPcTile.text
                                font.family: TsukiTheme.headingFace; font.pixelSize: Style.typePx(20, win)
                                font.weight: Font.Normal
                                color: addPcTile.ink
                            }
                        }
                    }
                    background: PcFrame {
                        action: pcsPage.empty
                        selected: pcsPage.addingPc
                        hovered: addPcTile.hovered
                        pressed: addPcTile.down
                        focused: addPcTile.focusVisible
                    }
                    onClicked: { win.pendingActivation = ""; pcsPage.addingPc = true; address.open() }
                    Keys.onReturnPressed: event => { if (!event.isAutoRepeat) pcsPage.primaryAction() }
                    Keys.onEnterPressed: event => { if (!event.isAutoRepeat) pcsPage.primaryAction() }
                    Keys.onMenuPressed: pcsPage.optionsAction()
                    Keys.onLeftPressed: win.stepPc(pcs.count, -1)
                    Keys.onRightPressed: if (findPcs.enabled) findPcs.forceActiveFocus()
                    Keys.onUpPressed: win.focusNavigation()
                    onActiveFocusChanged: if (activeFocus && visible && !win.modalOpen && !pcsPage.selectingEndpoint) {
                        pcsPage.addingPc = true;
                        pcList.positionViewAtEnd();
                    }
                }
            }
            Washi {
                anchors.fill: parent
                visible: win.task === "restore-library"
                ConsoleText { anchors.centerIn: parent; role: "title"; font.family: TsukiTheme.displayFace; text: qsTr("Connecting to your PC…") }
            }
        }
        Item {
            id: libraryPage
            objectName: "libraryPage"
            visible: win.route === "library"
            Layout.fillWidth: true
            Layout.fillHeight: true
            enabled: !win.task
            readonly property real gutter: Style.gutter(win)
            readonly property bool optionsAvailable: apps.count > 0 && browser.hasSelection && !gameSearch.activeFocus
            readonly property bool hasMultipleShelves: browser.hasMultipleShelves
            readonly property bool hiddenOnly: !apps.count && !!win.hostName && win.catalog.length > 0 && !win.allApps
            readonly property bool failed: !win.loading && !win.hostName && !!win.endpoint && !!win.libraryState
            readonly property string primaryVerb: gameSearch.activeFocus ?
                (LauncherNavigation.inputMethod === "controller" ? qsTr("Search") : browser.hasSelection ? qsTr("View results") : qsTr("Clear search")) :
                apps.count ? (browser.hasSelection ? browser.primaryVerb : qsTr("Clear search")) :
                recover.activeFocus ? recover.text : emptySleep.activeFocus ? qsTr("Sleep PC") : choose.text
            function clearSearch() {
                gameSearch.clear();
                win.focusPage();
            }
            function primaryAction() {
                if (gameSearch.activeFocus && LauncherNavigation.inputMethod === "controller")
                    Keyboard.openFor(gameSearch, win, false, () => browser.hasSelection ? browser.activeShelf : gameSearch);
                else if (gameSearch.activeFocus && browser.hasSelection) browser.focusContent();
                else if (apps.count && !browser.hasSelection) clearSearch();
                else if (apps.count) win.play(browser.selectedApp.appid);
                else if (recover.activeFocus && recover.enabled) recover.clicked();
                else if (emptySleep.activeFocus && emptySleep.enabled) sleepPc.open();
                else win.navigate("pcs");
            }
            function optionsAction() {
                if (optionsAvailable) win.showDetails(browser.selectedApp.appid);
            }
            ConsoleBackdrop {
                anchors.fill: parent
                opacity: 0.8
                artwork: libraryPage.visible ? ((details.visible && details.game ? details.game : browser.selectedApp).boxart || "") : ""
                reducedMotion: win.reducedMotion
            }
            GameBrowser {
                id: browser
                visible: apps.count > 0 && !details.visible
                anchors.fill: parent
                games: apps
                primaryOverride: win.launchModel.primary || ""
                history: recent
                query: gameSearch.text.trim()
                reducedMotion: win.reducedMotion
                hostName: win.hostName
                streamSummary: win.demoSelected ? qsTr("4K · 60 FPS · 10 seconds") :
                    qsTr("%1 × %2 · %3 FPS · %4 Mbps").arg(modeRows.streamWidth).arg(modeRows.streamHeight).arg(modeRows.fps).arg(rate.value / 1000)
                onPlayRequested: id => win.play(id)
                onDetailsRequested: id => win.showDetails(id)
                onSelectionChanged: (view, pointer) => win.remember(view, pointer)
                onFocusNotice: notice.focusDismiss()
                onFocusSearch: if (gameSearch.visible) gameSearch.forceActiveFocus(); else win.focusNavigation()
                onClearSearch: libraryPage.clearSearch()
            }
            Flickable {
                id: emptyScroll
                visible: apps.count === 0
                anchors.fill: parent
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                contentWidth: width; contentHeight: emptyColumn.y + emptyColumn.height + Style.px(16, win)
                function reveal(button) {
                    const top = emptyColumn.y + button.y;
                    if (contentY + height < top + button.height) contentY = top + button.height - height;
                    else if (contentY > top) contentY = top;
                }
                Column {
                    id: emptyColumn
                    x: libraryPage.gutter
                    y: Math.max(Style.px(12, win), Math.round((emptyScroll.height - height) * 0.4))
                    width: Math.min(parent.width - 2 * x, Style.px(650, win))
                    spacing: Style.px(18, win)
                    ConsoleText {
                        objectName: "emptyLibraryTitle"
                        width: parent.width; role: "display"; wrapMode: Text.Wrap
                        font.family: TsukiTheme.displayFace; font.weight: Font.Normal
                        text: libraryPage.hiddenOnly ? qsTr("All games hidden") : win.libraryState || qsTr("No games available")
                    }
                    ConsoleText {
                        width: parent.width; role: "secondary"; textFormat: Text.PlainText; wrapMode: Text.Wrap
                        text: win.loading ? qsTr("Waiting for the game list from %1.").arg(win.hostName || win.endpoint) :
                              libraryPage.failed && win.hosted ? qsTr("Check the host’s launch options and your client’s app permissions, then reopen Tsuki from Amaterasu.") :
                              libraryPage.failed ? qsTr("Check your connection to the host and try again.") :
                              libraryPage.hiddenOnly ? qsTr("View all apps to choose which games appear here.") :
                              qsTr("Add games to the host and open its library again.")
                    }
                    ConsoleButton {
                        id: recover
                        objectName: "libraryRecover"
                        visible: libraryPage.failed || libraryPage.hiddenOnly
                        primary: true
                        iconName: libraryPage.failed ? "refresh" : "visibility"
                        text: libraryPage.failed ? qsTr("Retry") : qsTr("View All Apps")
                        onClicked: {
                            if (libraryPage.hiddenOnly) {
                                win.allApps = true;
                                win.rebuild("");
                                win.focusPage();
                            } else win.browse(win.endpoint, false, win.allApps, false);
                        }
                        Keys.onUpPressed: win.focusNavigation()
                        Keys.onDownPressed: choose.forceActiveFocus()
                        onActiveFocusChanged: if (activeFocus) emptyScroll.reveal(recover)
                    }
                    ConsoleButton {
                        id: choose
                        visible: !win.loading
                        primary: !recover.visible
                        iconName: "monitor"
                        objectName: "emptyLibraryChoosePc"
                        text: win.hosted ? qsTr("Exit Tsuki") : qsTr("Choose PC"); onClicked: win.navigate("pcs")
                        Keys.onUpPressed: if (recover.visible) recover.forceActiveFocus(); else win.focusNavigation()
                        Keys.onDownPressed: if (emptySleep.visible) emptySleep.forceActiveFocus(); else notice.focusDismiss()
                        onActiveFocusChanged: if (activeFocus) emptyScroll.reveal(choose)
                    }
                    ConsoleButton {
                        id: emptySleep
                        objectName: "emptyHostSleepAction"
                        visible: !!win.hostName && win.pcInfo.sleep === true
                        text: qsTr("Sleep PC"); onClicked: sleepPc.open()
                        KeyNavigation.up: choose
                        Keys.onDownPressed: notice.focusDismiss()
                        onActiveFocusChanged: if (activeFocus) emptyScroll.reveal(emptySleep)
                    }
                }
                ScrollBar.vertical: ScrollBar { }
            }
        }
        Item {
            id: settingsPage
            visible: win.route === "settings"
            Layout.fillWidth: true
            Layout.fillHeight: true
            // Choose once on entry. A pointer moving across a gamepad form must
            // not replace the view under the focus cursor or scroll position.
            property bool desktopPreferences: true
            property Item activeRow: null
            property Item openPicker: null
            // This is navigation state, not a binding to activeFocus: opening a
            // modal must not unfold the rail or replace its return-focus target.
            property bool pluginPaneEntered: false
            readonly property bool foldPluginRail: win.category === 8 && pluginPaneEntered && !searching &&
                (win.width <= 1080 || (win.gamepadConnected && win.width <= 1280))
            readonly property bool searching: desktopPreferences && !!settingsFilter.text.trim()
            property string query: settingsFilter.text.trim().toLowerCase()
            onVisibleChanged: {
                if (visible) desktopPreferences = win.desktopPreferences;
                else { settingsFilter.clear(); pluginPaneEntered = false; }
            }
            Connections {
                target: win
                function onGamepadConnectedChanged() {
                    if (!win.gamepadConnected && settingsPage.visible) settingsPage.desktopPreferences = true;
                }
            }
            function focusCategories() { win.stepCategory(0); }
            function clearSearch() { settingsFilter.clear(); focusCategories(); }
            function focusRow(row) {
                const item = row && row.editorFocusStop ? row.editor : row;
                if (item && item.visible && item.enabled) item.forceActiveFocus();
            }
            function pickerClosed(picker) {
                if (openPicker !== picker) return;
                openPicker = null;
                const row = picker.settingsRowHost;
                const stop = row.editorFocusStop ? picker : row;
                if (!visible || win.modalOpen || win.task || !win.rowList().includes(stop)) return;
                // Qt can restore an earlier focus item (or none). The picker
                // belongs to this row even if selection changed the row list.
                focusRow(row);
                win.rememberSetting(stop);
            }
            function rowFocused(row) {
                activeRow = row;
                if (win.category === 8) pluginPaneEntered = true;
            }
            function activateRow(row) {
                if (row && row.visible && row.enabled && (!row.editor || row.editor.enabled)) row.activateSetting();
            }
            function openValueEditor(row, control, range) { bitrateEditor.openFor(row, control, range); }
            function showHelp(row) {
                if (!row) return;
                settingHelp.title = row.settingsLabel;
                settingHelp.message = row.settingsHelp || qsTr("Select to change this setting.");
                settingHelp.open();
            }
            // Follow the visible form, including a row's optional More help link.
            function tabInForm(from, backwards) {
                const stops = [foldPluginRail ? pluginBack : categoryRail.currentItem];
                for (const entry of win.settingGroups()[win.category]) {
                    if (!entry.visible) continue;
                    if (entry.enabled) stops.push(entry);
                    const link = (entry.settingsRowHost || entry).desktopHelpLink;
                    if (link && link.enabled) stops.push(link);
                }
                stops.push(settingsDone);
                const index = stops.indexOf(from);
                if (index < 0) return false;
                const next = stops[index + (backwards ? -1 : 1)];
                if (!next) return false;
                next.forceActiveFocus(backwards ? Qt.BacktabFocusReason : Qt.TabFocusReason);
                return true;
            }
            function handleRowKey(row, e) {
                if (win.modalOpen || !visible) return false;
                switch (e.key) {
                case Qt.Key_Tab: case Qt.Key_Backtab:
                    return desktopPreferences && tabInForm(win.activeFocusItem, e.key === Qt.Key_Backtab || !!(e.modifiers & Qt.ShiftModifier));
                case Qt.Key_Up: case Qt.Key_Down: win.stepRow(e.key === Qt.Key_Down ? 1 : -1); return true;
                case Qt.Key_Left: focusCategories(); return true;
                case Qt.Key_Right: return true;
                case Qt.Key_Menu: case Qt.Key_F1: showHelp(row); return true;
                case Qt.Key_Return: case Qt.Key_Enter: case Qt.Key_Space: activateRow(row); return true;
                }
                return false;
            }
            function searchCatalog() {
                const hits = [];
                win.settingGroups().forEach((group, category) => {
                    const section = win.categories[category];
                    // The manager has its own search. Don't index transient buttons
                    // from its current tab as global settings (or open it to search).
                    if (category === 8) {
                        hits.push({category: category, group: section, label: qsTr("Manage plugins"),
                            help: qsTr("Browse installed plugins, find available plugins and manage repositories.")});
                        return;
                    }
                    group.forEach(item => {
                        const row = item.settingsRowHost || item;
                        if (row.settingsLabel) hits.push({category: category, group: section, label: row.settingsLabel, help: row.settingsHelp || "", row: item});
                    });
                });
                return hits;
            }
            function chooseResult(hit) {
                if (!hit) return;
                settingsFilter.clear();
                win.category = hit.category;
                Qt.callLater(function() {
                    if (!hit.row) { win.enterRows(); return; }
                    const row = hit.row.settingsRowHost || hit.row;
                    if (hit.row.enabled) settingsPage.focusRow(row);
                    else { win.stepCategory(0); win.revealSetting(row); settingsPage.showHelp(row); }
                });
            }
            Shortcut {
                sequences: [StandardKey.Find]
                enabled: settingsPage.visible && settingsPage.desktopPreferences && !win.modalOpen && !win.task
                onActivated: { settingsFilter.forceActiveFocus(); settingsFilter.selectAll(); }
            }
            Item {
                id: desktopPanel
                objectName: "desktopSettingsPanel"
                visible: settingsPage.desktopPreferences
                anchors.fill: parent
                anchors.leftMargin: 24; anchors.rightMargin: 24
                anchors.topMargin: 14; anchors.bottomMargin: 16
            }
            Item {
                id: settingsToolbar
                objectName: "desktopSettingsToolbar"
                visible: settingsPage.desktopPreferences
                x: desktopPanel.x + 1; y: desktopPanel.y + 1
                width: desktopPanel.width - 2; height: settingsPage.foldPluginRail ? 50 : 74
                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 24; anchors.rightMargin: 20
                    spacing: 14
                    ConsoleButton {
                        id: pluginBack; objectName: "pluginCategoriesBack"
                        visible: settingsPage.foldPluginRail
                        text: qsTr("‹  Categories"); textOnly: true; font.pixelSize: 16
                        Layout.preferredHeight: 36
                        onClicked: settingsPage.focusCategories()
                        Keys.onTabPressed: function(event) {
                            if (event.modifiers & Qt.ShiftModifier) settingsFilter.forceActiveFocus(Qt.BacktabFocusReason);
                            else event.accepted = settingsPage.tabInForm(this, false);
                        }
                    }
                    ConsoleText {
                        Layout.fillWidth: true
                        visible: !settingsPage.foldPluginRail
                        text: qsTr("Settings")
                        font.family: TsukiTheme.displayFace; font.pixelSize: 24
                        elide: Text.ElideRight
                    }
                    Item { Layout.fillWidth: true; visible: settingsPage.foldPluginRail }
                    LauncherSearch {
                        id: settingsFilter
                        objectName: "settingsFilter"
                        Layout.preferredWidth: Math.min(360, Math.max(150, settingsToolbar.width * 0.37))
                        placeholderText: qsTr("Find a setting…")
                        onResetRequested: forceActiveFocus()
                        KeyNavigation.tab: settingsPage.searching ? settingsDone : settingsPage.foldPluginRail ? pluginBack : categoryRail.currentItem
                        Keys.onDownPressed: if (results.count) results.forceActiveFocus()
                        onAccepted: results.choose()
                        Keys.onEscapePressed: { clear(); win.stepCategory(0); }
                    }
                    ConsoleButton {
                        id: settingsDone
                        objectName: "desktopSettingsDone"
                        text: qsTr("Done")
                        primary: true
                        Layout.preferredWidth: Math.max(92, implicitWidth)
                        function previousStop() {
                            if (settingsPage.searching) settingsFilter.forceActiveFocus(Qt.BacktabFocusReason);
                            else settingsPage.tabInForm(settingsDone, true);
                        }
                        Keys.onBacktabPressed: previousStop()
                        Keys.onTabPressed: function(event) {
                            if (event.modifiers & Qt.ShiftModifier) previousStop();
                            else header.step(-1, 1, Qt.TabFocusReason);
                        }
                        onClicked: win.navigate(win.previous)
                    }
                }
            }
            Item {
                id: sectionPane
                objectName: "settingsSectionPane"
                x: desktopPanel.x + 1; y: settingsToolbar.y + settingsToolbar.height
                width: Math.min(252, Math.max(165, settingsPage.width * 0.25)); height: desktopPanel.y + desktopPanel.height - y - 1
                visible: settingsPage.desktopPreferences && !settingsPage.foldPluginRail
            }
            ListView {
                id: categoryRail
                objectName: "settingsCategoryList"
                visible: !settingsPage.foldPluginRail
                x: settingsPage.desktopPreferences ? sectionPane.x + 10 : Style.px(48, win)
                y: settingsPage.desktopPreferences ? sectionPane.y + 14 : Style.px(8, win)
                width: settingsPage.desktopPreferences ? sectionPane.width - 22 : Style.px(276, win)
                height: settingsPage.desktopPreferences ? sectionPane.height - 26 : settingsPage.height - y - Style.px(12, win)
                cacheBuffer: 1000; clip: true; boundsBehavior: Flickable.StopAtBounds
                spacing: settingsPage.desktopPreferences ? 3 : Style.px(4, win)
                model: win.categoryOrder; currentIndex: win.categoryOrder.indexOf(win.category)
                delegate: ConsoleButton {
                    required property int index
                    required property int modelData
                    width: categoryRail.width; height: settingsPage.desktopPreferences ? 40 : Style.px(52, win)
                    text: win.categories[modelData]; textOnly: true; textAlignment: Text.AlignLeft
                    leftPadding: width < 175 ? 6 : Style.px(18, win)
                    rightPadding: leftPadding
                    font.pixelSize: settingsPage.desktopPreferences ? 15 : Style.typePx(20, win)
                    selected: win.category === modelData
                    id: categoryButton
                    ink: selected ? TsukiTheme.selectedInk : TsukiTheme.text
                    font.weight: selected ? Font.DemiBold : Font.Medium
                    background: Rectangle {
                        radius: TsukiTheme.radius
                        color: categoryButton.selected ? TsukiTheme.selectedCard :
                               categoryButton.hovered ? TsukiTheme.cardHover : TsukiTheme.card
                        border.width: categoryButton.focusVisible ? 2 : 0
                        border.color: categoryButton.selected ? TsukiTheme.selectedCaption : TsukiTheme.focus
                    }
                    onActiveFocusChanged: if (activeFocus) win.category = modelData
                    onClicked: {
                        settingsFilter.clear(); win.category = modelData;
                        if (settingsPage.desktopPreferences && modelData !== 8) forceActiveFocus(); else win.enterRows();
                    }
                    Keys.onTabPressed: function(event) {
                        if (!settingsPage.desktopPreferences) event.accepted = false;
                        else if (event.modifiers & Qt.ShiftModifier) settingsFilter.forceActiveFocus(Qt.BacktabFocusReason);
                        else event.accepted = settingsPage.tabInForm(this, false);
                    }
                    Keys.onBacktabPressed: function(event) {
                        event.accepted = settingsPage.desktopPreferences;
                        if (event.accepted) settingsFilter.forceActiveFocus(Qt.BacktabFocusReason);
                    }
                    Keys.onReturnPressed: win.enterRows()
                    Keys.onEnterPressed: win.enterRows()
                    Keys.onRightPressed: win.enterRows()
                    Keys.onUpPressed: if (index === 0) win.focusNavigation(); else win.stepCategory(-1)
                    Keys.onDownPressed: if (index === categoryRail.count - 1) notice.focusDismiss(); else win.stepCategory(1)
                }
            }
            Washi {
                visible: !settingsPage.foldPluginRail
                color: Qt.alpha(TsukiTheme.surface, 0.83)
                radius: TsukiTheme.radius
                x: settingsPage.desktopPreferences ? sectionPane.x + sectionPane.width : categoryRail.x + categoryRail.width + Style.px(16, win)
                y: settingsPage.desktopPreferences ? sectionPane.y : 0
                width: (settingsPage.desktopPreferences ? desktopPanel.x + desktopPanel.width : parent.width) - x
                height: settingsPage.desktopPreferences ? sectionPane.height : parent.height
            }
            FocusScope {
                id: settingsRows
                visible: !settingsPage.searching
                x: settingsPage.foldPluginRail ? (settingsPage.desktopPreferences ? desktopPanel.x + 12 : Style.px(32, win)) :
                   settingsPage.desktopPreferences ? sectionPane.x + sectionPane.width + 16 : categoryRail.x + categoryRail.width + Style.px(48, win)
                y: settingsPage.desktopPreferences ? settingsToolbar.y + settingsToolbar.height + 7 : Style.px(8, win)
                width: settingsPage.width - x - (settingsPage.desktopPreferences ? settingsPage.width - desktopPanel.x - desktopPanel.width + 8 : Style.px(settingsPage.foldPluginRail ? 24 : 56, win))
                height: settingsPage.desktopPreferences ? desktopPanel.y + desktopPanel.height - y - 10 : settingsPage.height - y - Style.px(12, win)
                Keys.onLeftPressed: win.stepCategory(0)
                Flickable {
                    id: rowScroll
                    objectName: "settingsContentFlick"
                    anchors.fill: parent; anchors.bottomMargin: helpPanel.visible ? helpPanel.height + Style.px(12, win) : 0
                    contentWidth: width; contentHeight: rowsColumn.implicitHeight
                    clip: true; boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: ScrollBar { }
                    ColumnLayout {
                        id: rowsColumn
                        objectName: "settingsContentColumn"
                        width: rowScroll.width - Style.px(16, win); spacing: 0
                        Label {
                            Layout.fillWidth: true; text: win.categories[win.category]; visible: settingsPage.desktopPreferences && win.category < 7
                            font.family: TsukiTheme.displayFace; font.pixelSize: 22
                            color: TsukiTheme.accent
                            leftPadding: 12; topPadding: 5; bottomPadding: 6
                        }
                        ConsoleText {
                            Layout.fillWidth: true; leftPadding: 12; bottomPadding: 8
                            visible: win.category !== 4 && win.category < 7
                            role: "secondary"; wrapMode: Text.Wrap; textFormat: Text.PlainText
                            text: win.endpoint ? qsTr("Stream settings for %1").arg(win.hostName || win.endpoint) :
                                (win.demoSelected ? qsTr("Editing stream defaults. These do not change the Demo PC animation.") :
                                                    qsTr("Stream defaults for PCs without saved settings"))
                        }
                        ConsoleSettingRow {
                            settingsNavigation: settingsPage
                            visible: win.category === 1
                            Layout.fillWidth: true; editorFocusStop: true
                            labelItem: ConsoleText { text: qsTr("Audio configuration") }
                            description: qsTr("Select the speaker layout to stream from the host.")
                            editor: AutoResizingComboBox {
                                id: channels
                                objectName: "audioChannels"
                                model: [qsTr("Stereo"), qsTr("5.1 surround"), qsTr("7.1 surround")]
                                onActivated: win.saveVideo()
                            }
                        }
                        ConsoleCheckBox {
                            settingsNavigation: settingsPage
                            id: muteHost
                            visible: win.category === 1
                            Layout.fillWidth: true
                            text: qsTr("Mute host PC speakers while streaming")
                            description: qsTr("You must restart any game currently in progress for this setting to take effect")
                            checked: true
                            onToggled: win.saveVideo()
                        }
                        ConsoleCheckBox {
                            settingsNavigation: settingsPage
                            id: muteInactive
                            visible: win.category === 1
                            Layout.fillWidth: true
                            text: qsTr("Mute audio when Tsuki is in the background")
                            description: qsTr("Mute the stream when you switch to another window.")
                            onToggled: win.saveVideo()
                        }
                        ConsoleCheckBox {
                            settingsNavigation: settingsPage
                            objectName: win.launchModel.preference.id || ""
                            visible: win.category === 3 && !!win.launchModel.preference.visible
                            Layout.fillWidth: true
                            text: win.launchModel.preference.label || ""
                            description: win.launchModel.preference.description || ""
                            checked: win.launchModel.preference.checked === true
                            onToggled: {
                                if (!backend.setLaunchPreference(checked))
                                    win.note = qsTr("Could not save this PC’s session preference.");
                                win.launchSnapshot = backend.launchOptions ? backend.launchOptions() : {};
                                checked = Qt.binding(() => win.launchModel.preference.checked === true);
                            }
                        }
                        ConsoleCheckBox {
                            settingsNavigation: settingsPage
                            id: optimize
                            visible: win.category === 3
                            Layout.fillWidth: true
                            text: qsTr("Optimize game settings for streaming")
                            checked: true
                            onToggled: win.saveVideo()
                        }
                        InputSettings {
                            settingsNavigation: settingsPage
                            id: inputs
                            Layout.fillWidth: true
                            visible: win.category === 2
                            onEdited: win.saveVideo()
                        }
                        ConsoleCheckBox {
                            settingsNavigation: settingsPage
                            id: stats
                            visible: win.category === 6
                            Layout.fillWidth: true
                            text: qsTr("Show performance stats while streaming")
                            description: Qt.platform.os === "linux"
                                ? qsTr("Show frame rates, bitrate, network latency, frame drops and decoder timing. Toggle with Ctrl+Alt+Shift+S.")
                                : qsTr("Large timing panel. Compare CPU submit intervals with Windows independent-flip feedback. Toggle with Ctrl+Alt+Shift+S.")
                            onToggled: win.saveVideo()
                        }
                        ModeSettings {
                            settingsNavigation: settingsPage
                            id: modeRows
                            refreshRates: win.launcherPreferences.refreshRates || []
                            belowRefresh: videoSettings.active
                            visible: win.category === 0
                            Layout.fillWidth: true
                            onCommitted: win.saveVideo()
                        }
                        ConsoleSettingRow {
                            settingsNavigation: settingsPage
                            visible: win.category === 0
                            Layout.fillWidth: true; editorFocusStop: true
                            labelItem: ConsoleText { text: qsTr("Video codec") }
                            description: qsTr("Automatic selects a compatible codec for the host and client.") + "\n\n" + qsTr("Forcing a codec requires compatible decoding hardware or software.")
                            editor: AutoResizingComboBox {
                                id: formats
                                onActivated: {
                                    if (!currentValue) chroma.checked = false;
                                    rate.changedFamily();
                                    win.saveVideo();
                                }
                                textRole: "label"
                                valueRole: "value"
                                model: [
                                    {
                                        label: qsTr("Automatic"),
                                        value: ""
                                    },
                                    {
                                        label: "H.264",
                                        value: "h264"
                                    },
                                    {
                                        label: "HEVC",
                                        value: "hevc"
                                    },
                                    {
                                        label: "AV1",
                                        value: "av1"
                                    },
                                    {
                                        label: "PyroWave",
                                        value: "pyrowave"
                                    }
                                ]
                            }
                        }
                        ConsoleCheckBox {
                            settingsNavigation: settingsPage
                            id: chroma
                            Layout.fillWidth: true; visible: win.category === 0
                            enabled: !!formats.currentValue
                            text: qsTr("Enable YUV 4:4:4")
                            description: enabled ? qsTr("Good for streaming desktop and text-heavy games, but not recommended for fast-paced games.") : qsTr("Choose an explicit codec to request full-color chroma.")
                            onToggled: { rate.changedFamily(); win.saveVideo(); }
                        }

                        ConsoleSettingRow {
                            settingsNavigation: settingsPage
                            id: rateButton
                            visible: win.category === 0; Layout.fillWidth: true
                            labelItem: ConsoleText { text: qsTr("Video bitrate") }
                            description: qsTr("Lower the bitrate on slower connections. Raise it to increase image quality. Changes apply to the next stream.")
                            editor: ConsoleSlider {
                                from: rate.from; to: rate.to; stepSize: rate.stepSize
                                snapMode: Slider.SnapAlways
                                value: rate.value
                                onMoved: rate.settingsCommitted(value)
                                onSettingsCommitted: n => rate.settingsCommitted(n)
                            }
                        }
                        SettingsAction {
                            settingsNavigation: settingsPage
                            id: resetBitrate
                            visible: win.category === 0 && rate.manualKbps !== 0
                            text: qsTr("Use Default (%1 Mbps)").arg(rate.recommended / 1000)
                            onClicked: {
                                rate.manualKbps = 0;
                                win.saveVideo();
                                rateButton.forceActiveFocus();
                            }
                        }
                        ConsoleCheckBox {
                            settingsNavigation: settingsPage
                            Layout.fillWidth: true
                            id: unlockBitrate
                            visible: win.category === 6
                            text: qsTr("Unlock bitrate limit (Experimental)")
                            checked: rate.unlocked
                            onToggled: {
                                rate.unlocked = checked;
                                rate.changedFamily();
                                win.saveVideo();
                            }
                        }
                        SettingsAction {
                            settingsNavigation: settingsPage
                            id: paceButton
                            visible: win.category === 0 && rate.pyro
                            text: qsTr("Packet speed: %1").arg(pace.formatValue(pace.value))
                            onClicked: bitrateEditor.openFor(paceButton, pace, true)
                            ToolTip.text: qsTr("Packet transmission pace, not image bitrate. Zero lets the host choose.")
                        }
                        SettingsAction {
                            settingsNavigation: settingsPage
                            id: resetPace
                            visible: paceButton.visible && pace.value !== 0
                            text: qsTr("Use automatic packet speed")
                            onClicked: {
                                pace.settingsCommitted(0);
                                paceButton.forceActiveFocus();
                            }
                        }
                        SettingsAction {
                            settingsNavigation: settingsPage
                            id: calibrateButton
                            visible: paceButton.visible && Boolean(backend.calibration)
                            enabled: !!win.endpoint && !win.task && decodeChoice.currentValue !== "software"
                            text: qsTr("Calibrate PyroWave…")
                            onClicked: calibrationWizard.openFor(win.calibrationHosts(), win.endpoint, modeRows.fps)
                            ToolTip.text: qsTr("Test a paired PC and the local Vulkan decoder. PyroWave requires an automatic or hardware decoder.")
                        }
                        Label {
                            Layout.fillWidth: true
                            visible: win.category === 0 && settingsPage.desktopPreferences
                            text: qsTr("Display & pacing"); font.family: TsukiTheme.headingFace; font.pixelSize: 22; font.weight: Font.Bold; color: TsukiTheme.accent
                            leftPadding: 12; topPadding: 12; bottomPadding: 6
                        }
                        PresentationSettings {
                            settingsNavigation: settingsPage
                            id: presentRows
                            Layout.fillWidth: true
                            visible: win.category === 0
                            vrr: videoSettings.values[0] === 1
                            onEdited: win.saveVideo()
                        }
                        ConsoleSettingRow {
                            settingsNavigation: settingsPage
                            visible: win.category === 6
                            Layout.fillWidth: true; editorFocusStop: true
                            labelItem: ConsoleText { text: qsTr("Video decoder") }
                            description: qsTr("Choose whether to decode frames using the GPU or software.")
                            editor: AutoResizingComboBox {
                                id: decodeChoice
                                textRole: "label"
                                valueRole: "key"
                                model: [
                                    {
                                        label: qsTr("Automatic (Recommended)"),
                                        key: "auto"
                                    },
                                    {
                                        label: qsTr("Force software"),
                                        key: "software"
                                    },
                                    {
                                        label: qsTr("Force hardware"),
                                        key: "hardware"
                                    }
                                ]
                                onActivated: win.saveVideo()
                            }
                        }
                        VrrVideoSettings {
                            id: videoSettings
                            streamFps: modeRows.fps
                            settingsNavigation: settingsPage
                            Layout.fillWidth: true
                            visible: win.category === 0
                            onEdited: function (settings, rateModeChanged) {
                                backend.saveVrr(win.endpoint, settings);
                                if (rateModeChanged) win.saveVideo();
                            }
                        }
                        JudderRepairSettings {
                            id: repairSettings
                            toleranceUs: videoSettings.active ? videoSettings.values[4] : 500
                            manager: backend.plugins
                            settingsNavigation: settingsPage
                            Layout.fillWidth: true
                            visible: win.category === 0 && available
                            onFailed: message => win.note = message
                        }
                        ConsoleCheckBox {
                            settingsNavigation: settingsPage
                            Layout.fillWidth: true
                            id: mono
                            visible: win.category === 0
                            text: qsTr("Grayscale")
                            onToggled: backend.savePreference(win.endpoint, "grayscale", checked)
                        }
                        ConsoleCheckBox {
                            settingsNavigation: settingsPage
                            Layout.fillWidth: true
                            id: pq
                            onToggled: win.saveVideo()
                            text: qsTr("Request HDR")
                            description: qsTr("Requires a 10-bit codec and HDR support on both the host and client.")
                            visible: win.category === 0
                            enabled: !!formats.currentValue && formats.currentValue !== "h264"
                        }
                        InterfaceSettings {
                            settingsNavigation: settingsPage
                            id: interfaceRows
                            visible: win.category === 4
                            Layout.fillWidth: true
                            preferences: win.launcherPreferences
                            reducedMotion: win.reducedMotion
                            onMotionChangedByUser: reduced => {
                                win.reducedMotion = reduced;
                                backend.setReducedMotion(reduced);
                            }
                            onModeChosen: mode => windowMode.choose(mode)
                            fullscreen: windowMode.fullscreen
                            onToggleFullscreen: win.toggleFullscreen()
                        }
                        ConsoleCheckBox {
                            id: demoToggle
                            objectName: "testModeToggle"
                            settingsNavigation: settingsPage
                            Layout.fillWidth: true
                            visible: win.category === 5
                            text: qsTr("Test mode")
                            description: qsTr("Show a paired Demo PC with a local test stream. No network connection is needed.")
                            checked: win.launcherPreferences.testMode
                            onToggled: win.launcherPreferences.testMode = checked
                        }
                        ConsoleCheckBox {
                            id: coreSandboxToggle
                            objectName: "sandboxCorePluginsToggle"
                            settingsNavigation: settingsPage
                            Layout.fillWidth: true
                            visible: win.category === 5 && workersAvailable && !win.restrictedScene
                            text: qsTr("Sandbox core plugins")
                            readonly property bool workersAvailable: ["linux", "windows", "osx"].includes(Qt.platform.os)
                            readonly property bool pending: checked !== win.launcherPreferences.activeCoreSandbox
                            description: {
                                if (pending && !checked)
                                    return qsTr("Restart Tsuki to run core plugins natively with full client access. Local filters stay isolated.");
                                if (!checked)
                                    return qsTr("Core plugins run natively with full client access. Local filters stay isolated.");
                                if (Qt.platform.os === "osx")
                                    return pending ? qsTr("Restart Tsuki to isolate packaged media and external launcher scenes.") : qsTr("Signed media and offscreen launcher workers run in App Sandbox. Tsuki controls the display and device access.");
                                if (pending && !workersAvailable)
                                    return qsTr("Restart Tsuki to block external core plugins. This platform cannot run isolated workers.");
                                if (!workersAvailable)
                                    return qsTr("This platform cannot run isolated workers. External core plugins are blocked. Restart Tsuki after changes.");
                                if (pending)
                                    return qsTr("Restart Tsuki to isolate core plugins. They still have full client access until then.");
                                return qsTr("Keep third-party core plugins separate from Tsuki and its built-in plugins. Turning this off gives core plugins full client access after restart.");
                            }
                            checked: win.launcherPreferences.sandboxCorePlugins
                            onToggled: win.launcherPreferences.sandboxCorePlugins = checked
                        }
                        ConsoleCheckBox {
                            settingsNavigation: settingsPage
                            Layout.fillWidth: true
                            id: traceToggle
                            description: Qt.platform.os === "linux"
                                ? qsTr("Reconnect to record presentation timing and PyroWave GPU diagnostics. Recording uses disk space until you disconnect.")
                                : qsTr("Reconnect to record the selected presentation mode under Desktop/vrr-diagnostics. Recording uses disk and time.")
                            visible: win.category === 5 && !win.restrictedScene
                            text: qsTr("Trace presentation frames for debugging")
                            checked: win.tracing
                            onToggled: {
                                win.tracing = checked;
                                win.saveVideo();
                            }
                        }
                        SettingsAction {
                            settingsNavigation: settingsPage
                            id: exportButton
                            ToolTip.text: qsTr("Disconnect before exporting. Review hardware and connection details before sharing; nothing is uploaded.")
                            visible: win.category === 5 && !win.restrictedScene
                            enabled: !win.exporting && !win.task
                            text: win.exporting ? qsTr("Exporting…") : qsTr("Export latest recording (ZIP)")
                            onClicked: {
                                win.exporting = true;
                                win.exportNote = "";
                                if (!backend.exportLatest()) {
                                    win.exporting = false;
                                    win.exportNote = qsTr("Cannot export while the client is busy or the diagnostics folder is unavailable.");
                                }
                            }
                        }
                        SettingsAction {
                            settingsNavigation: settingsPage
                            id: folderButton
                            visible: win.category === 5 && !win.restrictedScene
                            text: qsTr("Open diagnostics folder")
                            onClicked: {
                                let url = backend.diagnosticsFolder();
                                if (!url || !url.toString() || !Qt.openUrlExternally(url))
                                    win.exportNote = qsTr("No diagnostics folder could be opened.");
                            }
                        }
                        ConsoleText {
                            visible: win.category === 5 && !!win.exportNote
                            text: win.exportNote
                            textFormat: Text.PlainText
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                        }
                        SettingsAction {
                            id: providerDisclosure; objectName: "providerDisclosure"
                            settingsNavigation: settingsPage
                            visible: win.category === 5
                            property bool expanded: false
                            text: expanded ? qsTr("Hide built-in components") : qsTr("Show built-in components")
                            onClicked: {
                                expanded = !expanded;
                                if (expanded && !backend.plugins.loaded && !backend.plugins.busy)
                                    backend.plugins.run("state", []); // local inventory, never a repository refresh
                                Qt.callLater(alignSummary);
                            }
                            function alignSummary() {
                                if (!visible) return;
                                if (expanded) rowScroll.contentY = Math.min(mapToItem(rowsColumn, 0, 0).y,
                                    Math.max(0, rowScroll.contentHeight - rowScroll.height));
                                else win.revealSetting(providerDisclosure);
                            }
                        }
                        ColumnLayout {
                            id: providerInventory; objectName: "providerInventory"
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.px(16, win); Layout.rightMargin: Layout.leftMargin
                            spacing: Style.px(6, win)
                            visible: providerDisclosure.visible && providerDisclosure.expanded
                            ConsoleText {
                                Layout.fillWidth: true; role: "secondary"; wrapMode: Text.Wrap
                                text: qsTr("Components included in this backend. This inventory does not indicate which decoder, renderer or device a stream is using.")
                            }
                            ConsoleText {
                                Layout.fillWidth: true; role: "secondary"; textFormat: Text.PlainText; wrapMode: Text.Wrap
                                visible: !providerList.count
                                text: backend.plugins.busy ? qsTr("Reading component inventory…") :
                                    backend.plugins.loaded ? qsTr("This backend reports no built-in components.") :
                                    qsTr("Component inventory unavailable. Close and reopen this section to try again.")
                            }
                            Repeater {
                                id: providerList; model: providerInventory.visible ? (backend.plugins.providers || []) : []
                                onCountChanged: if (providerDisclosure.activeFocus) Qt.callLater(providerDisclosure.alignSummary)
                                ColumnLayout {
                                    required property var modelData
                                    Layout.fillWidth: true; spacing: 1
                                    ConsoleText {
                                        Layout.fillWidth: true; textFormat: Text.PlainText; wrapMode: Text.Wrap
                                        text: modelData.name || modelData.id
                                    }
                                    ConsoleText {
                                        Layout.fillWidth: true; role: "caption"; textFormat: Text.PlainText; wrapMode: Text.WrapAnywhere
                                        text: [modelData.id, modelData.version ? qsTr("Version %1").arg(modelData.version) : qsTr("Version not reported"), modelData.contract].join(" · ")
                                    }
                                }
                            }
                            ConsoleText {
                                Layout.fillWidth: true; role: "secondary"; wrapMode: Text.Wrap; textFormat: Text.PlainText
                                objectName: "activePluginSummary"
                                visible: !win.restrictedScene
                                property var ids: backend.activePluginIds || []
                                // These are session identities. The installed package with
                                // the same ID may have changed or no longer exist.
                                property var names: backend.activePluginNames || []
                                text: ids.length ? qsTr("External plugins in use: %1").arg(ids.map((id, i) =>
                                    names[i] ? names[i] + " (" + id + ")" : id).join(", ")) : qsTr("No external plugins in use.")
                            }
                        }
                        ConsoleSettingRow {
                            settingsNavigation: settingsPage
                            visible: win.category === 6 && !win.restrictedScene
                            Layout.fillWidth: true
                            editorFocusStop: true
                            labelItem: ConsoleText { text: qsTr("Tsuki update channel") }
                            description: qsTr("Pre-Release includes preview builds in application update notifications.")
                            editor: AutoResizingComboBox {
                                id: prereleaseUpdates
                                model: [qsTr("Stable"), qsTr("Pre-Release")]
                                currentIndex: win.launcherUpdates.notifyPrereleases ? 1 : 0
                                onActivated: win.launcherUpdates.notifyPrereleases = currentIndex === 1
                            }
                        }
                        ConsoleCheckBox {
                            settingsNavigation: settingsPage
                            Layout.fillWidth: true
                            id: automaticReleaseChecks
                            visible: win.category === 6 && !win.restrictedScene && win.launcherUpdates.automaticChecks !== undefined
                            text: qsTr("Check for Tsuki releases at startup and daily")
                            checked: win.launcherUpdates.automaticChecks === true
                            onToggled: win.launcherUpdates.automaticChecks = checked
                        }
                        ConsoleCheckBox {
                            settingsNavigation: settingsPage
                            Layout.fillWidth: true
                            id: discoveryToggle
                            visible: !win.hosted && win.category === 6
                            text: qsTr("Automatically find PCs on the local network")
                            checked: win.autoDiscover
                            onToggled: {
                                if (win.launcherActions) {
                                    if (!win.launcherActions.setAutoDiscovery(checked))
                                        win.note = qsTr("Could not start the discovery request.");
                                } else {
                                    backend.setAutoDiscovery(checked);
                                    win.updateDiscovery(checked);
                                }
                                checked = Qt.binding(() => win.autoDiscover);
                            }
                        }
                        ConsoleCheckBox {
                            settingsNavigation: settingsPage
                            Layout.fillWidth: true
                            id: graph
                            description: qsTr("The timing graph measures submission intervals, not scanout.")
                            visible: win.category === 6
                            text: qsTr("Show submit timing graph (F3)")
                            onToggled: backend.savePreference(win.endpoint, "overlay", checked)
                        }
                        ConsoleText {
                            role: "secondary"
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            visible: win.category < 7 && !settingsPage.desktopPreferences
                            text: [qsTr("Requested size, FPS, codec and HDR apply on reconnect. Actual presentation depends on the host, decoder and display."), qsTr("Local output uses the selected speaker layout. If the device cannot open, this session requests host playback."), qsTr("The viewer forwards standard controls from mapped gamepads. DualSense touchpad clicks and finger touches require a compatible PlayStation virtual controller on the host. DualSense feedback and controller speaker audio depend on the host and controller connection. Motion is forwarded on request from a compatible host. System secure attention cannot be captured."), qsTr("Disconnect closes the viewer without quitting the host game. Remote quit requires authenticated host support. Sleep is a separate confirmed PC action."), qsTr("This preference affects the launcher, not stream presentation."), qsTr("Reconnect to record the selected presentation mode under Desktop/vrr-diagnostics. Recording uses disk and time. Disconnect before exporting. Review hardware and connection details before sharing; nothing is uploaded."), qsTr("The timing graph measures submission intervals, not scanout.")][win.category] ?? ""
                        }
                        PluginSettings {
                            id: pluginRows; objectName: "pluginSettings"
                            preferences: win.launcherPreferences
                            manager: backend.plugins
                            activeIds: backend.activePluginIds || []
                            activeRevisions: backend.activePluginRevisions || ({})
                            grayscale: mono.checked
                            faceSwap: inputs.swapPad
                            settingsNavigation: settingsPage
                            visible: win.category === 8 && !win.restrictedScene
                            Layout.fillWidth: true
                        }
                        SettingsAction {
                            id: managePlugins
                            objectName: "managePlugins"
                            settingsNavigation: settingsPage
                            visible: win.category === 8 && win.restrictedScene && typeof backend.plugins.openBuiltIn === "function"
                            Layout.fillWidth: true
                            text: qsTr("Install or manage plugins…")
                            onClicked: backend.plugins.openBuiltIn(true)
                        }
                        SettingsAction {
                            id: trustedPluginSettings
                            objectName: "trustedPluginSettings"
                            settingsNavigation: settingsPage
                            visible: win.category === 8 && win.restrictedScene
                            Layout.fillWidth: true
                            text: qsTr("Open Tsuki’s plugin settings")
                            onClicked: backend.plugins.showSettings()
                        }
                        AboutSettings {
                            settingsNavigation: settingsPage
                            id: aboutRows
                            restrictedScene: win.restrictedScene
                            visible: win.category === 7
                            Layout.fillWidth: true
                            updates: win.launcherUpdates
                            onQuitRequested: quitDialog.open()
                        }
                    }
                }
                Washi {
                    id: helpPanel
                    objectName: "helpPanel"
                    visible: !settingsPage.desktopPreferences && win.category !== 8 && !providerInventory.visible
                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                    height: Style.px(114, win)
                    InkFrame { anchors.fill: parent; weight: 4 }
                    Column {
                        anchors.fill: parent; anchors.margins: Style.px(16, win); spacing: Style.px(6, win)
                        ConsoleText { width: parent.width; role: "heading"; text: settingsPage.activeRow ? settingsPage.activeRow.settingsLabel : win.categories[win.category]; elide: Text.ElideRight }
                        ConsoleText { width: parent.width; role: "secondary"; maximumLineCount: 2; elide: Text.ElideRight; wrapMode: Text.Wrap; text: settingsPage.activeRow && settingsPage.activeRow.settingsHelp || qsTr("Select a setting to see help.") }
                    }
                }
            }
            DesktopSettingsResults {
                id: results
                visible: settingsPage.searching; x: settingsRows.x; y: settingsRows.y; width: settingsRows.width; height: settingsRows.height
                query: settingsPage.query
                catalog: visible ? settingsPage.searchCatalog() : []
                onPicked: hit => settingsPage.chooseResult(hit)
                Keys.onReturnPressed: choose()
                Keys.onEnterPressed: choose()
                Keys.onEscapePressed: { settingsFilter.clear(); settingsFilter.forceActiveFocus(); }
            }
        }
        LauncherNotice {
            id: notice
            Keys.onUpPressed: win.focusPage()
            Keys.onDownPressed: win.focusNavigation()
            visible: !cli.active && !!message && (!win.task || ["probe", "test-network", "sleep"].includes(win.task)) && !pairing.visible
            busy: !!win.task
            message: win.note || (!win.task && win.route !== "settings" && aboutRows.moduleNotice !== win.dismissedModuleNotice
                                 ? aboutRows.moduleNotice : "")
            Layout.fillWidth: true
            onDismissed: {
                if (win.note) win.note = "";
                else win.dismissedModuleNotice = message;
                win.focusPage();
            }
        }
        Item {
            visible: win.route !== "settings" || !settingsPage.desktopPreferences
            Layout.fillWidth: true
            Layout.preferredHeight: Style.px(60, win)
            Washi { anchors.fill: parent }
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Style.gutter(win); anchors.rightMargin: anchors.leftMargin
                spacing: Style.px(win.width < 750 ? 12 : 28, win)
                visible: !win.modalOpen && !win.task
                readonly property bool pad: LauncherNavigation.inputMethod === "controller"
                readonly property bool pageActions: !header.focusWithin && !notice.focusWithin && !findPcs.activeFocus
                LauncherHint {
                    objectName: "footerConfirm"
                    keyLabel: win.controllerLabel("confirm"); gamepad: parent.pad
                    text: notice.focusWithin ? notice.actionText : findPcs.activeFocus ? findPcs.text :
                          fullscreen.activeFocus ? fullscreen.text : header.focusWithin ? qsTr("Select") :
                          win.route === "pcs" ? pcsPage.primaryVerb :
                          win.route === "library" ? libraryPage.primaryVerb :
                          (settingsRows.activeFocus && settingsPage.activeRow && !settingsPage.activeRow.settingsAction ? qsTr("Change") : qsTr("Select"))
                    onClicked: win.footerConfirm()
                }
                LauncherHint {
                    objectName: "footerBack"
                    keyLabel: win.controllerLabel("back"); gamepad: parent.pad
                    text: win.route === "pcs" ? qsTr("Quit") : qsTr("Back"); onClicked: win.back()
                }
                LauncherHint {
                    objectName: "footerOptions"
                    visible: parent.pageActions && (win.route === "pcs" ? pcsPage.optionsAvailable && pcsPage.host.endpoint !== win.demoKey :
                        win.route === "library" ? libraryPage.optionsAvailable : win.category !== 8 && settingsRows.activeFocus && !!settingsPage.activeRow && !!settingsPage.activeRow.settingsHelp)
                    keyLabel: win.controllerLabel("options"); gamepad: parent.pad
                    text: win.route === "pcs" ? qsTr("Options") : win.route === "library" ? qsTr("Details") : qsTr("Help")
                    onClicked: {
                        if (win.route === "pcs") pcsPage.optionsAction();
                        else if (win.route === "library") libraryPage.optionsAction();
                        else win.showSettingHelp();
                    }
                }
                LauncherHint {
                    objectName: "footerScan"
                    visible: parent.pageActions && win.route === "pcs"
                    keyLabel: parent.pad ? win.controllerLabel("done") : "F5"
                    gamepad: parent.pad
                    text: win.scanning ? qsTr("Searching…") : qsTr("Find PCs")
                    enabled: !win.scanning
                    onClicked: win.scan()
                }
                LauncherHint {
                    objectName: "footerQuitHost"
                    visible: parent.pageActions && win.route === "library" && !!win.quitAppId && !gameSearch.activeFocus
                    keyLabel: parent.pad ? win.controllerLabel("done") : qsTr("Del")
                    gamepad: parent.pad
                    text: qsTr("Quit host game…")
                    onClicked: win.confirmHostQuit(win.quitAppId)
                }
                LauncherHint {
                    objectName: "footerRows"
                    visible: parent.pageActions && win.route === "library" && libraryPage.hasMultipleShelves &&
                        (!win.quitAppId || win.width >= 800)
                    keyLabel: "↑↓"; text: qsTr("Rows"); actionable: false
                    enabled: false
                }
                Item { Layout.fillWidth: true }
                ConsoleText {
                    visible: parent.pageActions && win.route === "settings" && settingsRows.activeFocus && win.width >= 800
                    role: "caption"; text: qsTr("◀  Categories")
                }
                ConsoleText {
                    visible: win.width >= 1100
                    role: "caption"
                    text: (pluginRows.visible && settingsRows.activeFocus ? qsTr("%1  Plugin tabs") : qsTr("%1  Sections")).arg(win.controllerLabel("sections"))
                }
            }
        }
    }
    property var lastRow: ({})
    // Entries are shared by navigation and search. Do not infer them from
    // effective visibility: hidden category panes still need to be searchable.
    function settingGroups() {
        let video = [modeRows.resolutionRow, modeRows.rateRow, formats, chroma, rateButton];
        if (rate.manualKbps) video.push(resetBitrate);
        if (rate.pyro) {
            video.push(paceButton);
            if (pace.value) video.push(resetPace);
            if (backend.calibration) video.push(calibrateButton);
        }
        return [[...video, ...presentRows.rows, ...videoSettings.rows, ...(repairSettings.available ? [repairSettings] : []), mono, pq],
                [channels, muteHost, muteInactive], inputs.rows, [optimize], interfaceRows.rows,
                [demoToggle, coreSandboxToggle, traceToggle, exportButton, folderButton, providerDisclosure],
                [stats, unlockBitrate, decodeChoice, prereleaseUpdates, automaticReleaseChecks, discoveryToggle, graph], aboutRows.rows,
                win.restrictedScene ? [managePlugins, trustedPluginSettings] : pluginRows.rows];
    }
    function rowList() {
        return settingGroups()[category].filter(r => r.visible && r.enabled);
    }
    onCategoryChanged: {
        settingsPage.activeRow = null;
        settingsPage.pluginPaneEntered = false;
        rowScroll.contentY = 0;
    }
    function stepCategory(delta) {
        settingsPage.pluginPaneEntered = false;
        const index = Math.max(0, Math.min(categoryOrder.length - 1, categoryOrder.indexOf(category) + delta));
        category = categoryOrder[index];
        categoryRail.positionViewAtIndex(index, ListView.Contain);
        categoryRail.forceLayout();
        if (categoryRail.currentItem)
            categoryRail.currentItem.forceActiveFocus();
    }
    function enterRows() {
        if (pluginRows.visible && LauncherNavigation.inputMethod === "controller") {
            pluginRows.openBrowser();
            return;
        }
        if (category === 8) settingsPage.pluginPaneEntered = true;
        let rows = rowList(), i = rows.indexOf(lastRow[category]);
        if (rows.length)
            rows[Math.max(0, i)].forceActiveFocus();
    }
    function confirmSetting() {
        if (modalOpen || task || !settingsPage.activeRow) return false;
        settingsPage.activateRow(settingsPage.activeRow);
        return true;
    }
    function stepRow(delta) {
        // The read-only inventory has one focus stop, not a button per provider.
        // Pan its contents with the pad, then resume normal row navigation.
        if (providerDisclosure.activeFocus && providerInventory.visible) {
            const top = providerDisclosure.mapToItem(rowsColumn, 0, 0).y;
            const maximum = Math.max(0, rowScroll.contentHeight - rowScroll.height);
            const minimum = Math.min(top, maximum);
            const y = Math.max(minimum, Math.min(maximum, rowScroll.contentY + delta * rowScroll.height * 0.7));
            if (Math.abs(y - rowScroll.contentY) >= 1) { rowScroll.contentY = y; return; }
        }
        const rows = rowList(), i = rows.indexOf(lastRow[category]);
        if (rows.length) rows[Math.max(0, Math.min(rows.length - 1, i + delta))].forceActiveFocus();
    }
    function revealSetting(row) {
        // Search results and plugin delegates can disappear while a queued
        // focus/scroll update is waiting for layout.
        if (!row || !rowsColumn || !row.visible || typeof row.mapToItem !== "function") return;
        const y = row.mapToItem(rowsColumn, 0, 0).y;
        if (y < rowScroll.contentY) rowScroll.contentY = y;
        else if (y + row.height > rowScroll.contentY + rowScroll.height)
            rowScroll.contentY = Math.max(0, y + row.height - rowScroll.height);
    }
    function rememberSetting(stop) {
        lastRow[category] = stop;
        const row = stop.settingsRowHost || stop;
        settingsPage.rowFocused(row);
        revealSetting(row);
    }
    onActiveFocusItemChanged: {
        if (settingsRows && settingsRows.activeFocus && !modalOpen) {
            const entries = rowList();
            for (let item = activeFocusItem; item && item !== settingsRows; item = item.parent) {
                const stop = item.editorFocusStop ? item.editor : item;
                if (entries.includes(stop)) {
                    rememberSetting(stop);
                    break;
                }
            }
        }
    }
    Shortcut { sequence: "Down"; enabled: settingsRows.activeFocus && win.category !== 8 && !win.modalOpen; onActivated: win.stepRow(1) }
    Shortcut { sequence: "Up"; enabled: settingsRows.activeFocus && win.category !== 8 && !win.modalOpen; onActivated: win.stepRow(-1) }
    NavigableDialog {
        id: settingHelp
        property string message
        width: Math.min(600, win.width - 48)
        contentItem: ColumnLayout {
            ConsoleText { Layout.fillWidth: true; text: settingHelp.message; textFormat: Text.PlainText; wrapMode: Text.Wrap }
            ConsoleButton { id: closeHelp; text: qsTr("Close"); onClicked: settingHelp.close() }
        }
        onOpened: closeHelp.forceActiveFocus()
    }
    Confirmation {
        id: sleepPc
        title: qsTr("Put the host PC to sleep?")
        message: qsTr("Close apps and sessions on the host first. You’ll need a way to wake the PC remotely.")
        confirmText: qsTr("Sleep PC")
        onAccepted: {
            win.note = qsTr("Requesting sleep…");
            win.run("sleep", []);
        }
    }
    NavigableDialog {
        id: hostDetails
        width: Math.min(650, win.width - 40)
        title: qsTr("PC details")
        standardButtons: Dialog.Close
        contentItem: ConsoleText {
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            text: qsTr("Active address: %1").arg(win.endpoint) + "\n" + Object.entries({
                name: qsTr("PC name"),
                id: qsTr("UUID"),
                local: qsTr("Local address"),
                remote: qsTr("Remote address"),
                ipv6: "IPv6",
                mac: "MAC",
                httpsPort: qsTr("HTTPS port"),
                game: qsTr("Running game ID")
            }).map(([key, label]) => label + ": " + (win.pcInfo[key] || qsTr("Unknown"))).join("\n") + "\n" + qsTr("Last paired snapshot; not proof of current availability.")
        }
    }
    readonly property string selectedPcLabel: pcsPage.host && pcsPage.host.endpoint === win.endpoint ?
        pcsPage.host.label : win.hostName || win.endpoint
    NavigableDialog {
        id: pcActions
        objectName: "pcActions"
        width: Math.min(win.width - 40, Style.px(610, win))
        component Option: ConsoleButton {
            Layout.fillWidth: true
            Layout.preferredHeight: Style.px(48, win)
            textOnly: true
            textAlignment: Text.AlignLeft
            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width; height: 1; color: TsukiTheme.rule
            }
        }
        onOpened: optionsScroll.contentY = 0
        title: qsTr("PC options")
        standardButtons: Dialog.Close
        height: Math.min(implicitHeight, win.height - 2 * Style.px(16, win))
        contentItem: Flickable {
            id: optionsScroll
            implicitHeight: pcOptionRows.implicitHeight
            contentWidth: width; contentHeight: pcOptionRows.height
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            ScrollBar.vertical: ScrollBar { }
            Connections {
                target: win
                function onActiveFocusItemChanged() {
                    const item = win.activeFocusItem;
                    if (!pcActions.visible || !PopupFocus.contains(pcOptionRows, item)) return;
                    const top = item.mapToItem(pcOptionRows, 0, 0).y;
                    if (top < optionsScroll.contentY) optionsScroll.contentY = top;
                    else if (top + item.height > optionsScroll.contentY + optionsScroll.height)
                        optionsScroll.contentY = top + item.height - optionsScroll.height;
                }
            }
            ColumnLayout {
                id: pcOptionRows
                spacing: Style.px(3, win)
                width: optionsScroll.width - (height > optionsScroll.height ? Style.px(12, win) : 0)
                ConsoleText {
                    Layout.fillWidth: true
                    Layout.bottomMargin: Style.px(8, win)
                    text: win.selectedPcLabel === win.endpoint ? win.endpoint : win.selectedPcLabel + "  ·  " + win.endpoint
                    elide: Text.ElideMiddle
                    color: TsukiTheme.muted
                    textFormat: Text.PlainText
                }
                Option {
                    iconName: "refresh"
                    text: qsTr("PC status")
                    onClicked: {
                        pcActions.close();
                        win.note = qsTr("Checking PC status…");
                        win.run("probe", []);
                    }
                }
                Option {
                    iconName: "verified_user"
                    text: qsTr("Pair…")
                    onClicked: {
                        pcActions.close();
                        pairing.open();
                    }
                }
                Option {
                    iconName: "sports_esports"
                    text: qsTr("View All Apps")
                    onClicked: {
                        pcActions.close();
                        win.browse(win.endpoint, false, true);
                    }
                }
                Option {
                    iconName: "brightness_5"
                    text: qsTr("Wake PC")
                    visible: win.pcStatus === "unavailable" && !!(win.pcInfo.canWake || win.pcInfo.mac)
                    onClicked: {
                        pcActions.close();
                        win.wake();
                    }
                }
                Option {
                    iconName: "public"
                    text: qsTr("Test Network")
                    onClicked: {
                        pcActions.close();
                        win.note = qsTr("Testing connectivity…");
                        win.run("test-network", []);
                    }
                }
                Option {
                    iconName: "tune"
                    text: qsTr("Rename PC…")
                    onClicked: {
                        pcActions.close();
                        renamePc.open();
                    }
                }
                Option {
                    iconName: "info"
                    text: qsTr("View Details")
                    onClicked: {
                        pcActions.close();
                        hostDetails.open();
                    }
                }
                Option {
                    iconName: "error_outline"
                    text: qsTr("Remove PC…")
                    onClicked: {
                        pcActions.close();
                        deletePc.open();
                    }
                }
            }
        }
    }
    NavigableDialog {
        id: renamePc
        width: Math.min(win.width - 40, 440)
        title: qsTr("Rename PC")
        standardButtons: Dialog.Cancel
        onOpened: {
            newName.text = win.selectedPcLabel;
            newName.forceActiveFocus();
            newName.selectAll();
        }
        contentItem: ColumnLayout {
            TextField {
                id: newName
                background: InkField { focused: newName.activeFocus }
                objectName: "renamePcField"
                Layout.fillWidth: true
                Accessible.name: qsTr("PC name")
                selectByMouse: true
                onAccepted: if (saveName.enabled) saveName.clicked()
                maximumLength: win.launcherActions ? 64 : 128
                Keys.onReturnPressed: function (e) {
                    if (LauncherNavigation.inputMethod === "controller")
                        win.editField(newName, false);
                    else
                        e.accepted = false;
                }
            }
            ConsoleButton {
                id: saveName
                primary: true
                text: qsTr("Save name")
                enabled: !!newName.text.trim()
                onClicked: {
                    if (win.launcherActions && backend.savedPcs()[win.endpoint] !== undefined) {
                        if (!win.launcherActions.renamePc(win.endpoint, newName.text.trim()))
                            win.note = qsTr("Could not start the rename request.");
                    } else {
                        backend.rememberPc(win.endpoint, newName.text.trim());
                        win.candidate(win.endpoint, newName.text.trim());
                    }
                    renamePc.close();
                }
            }
        }
    }
    Confirmation {
        id: deletePc
        title: qsTr("Remove %1?").arg(win.selectedPcLabel)
        message: qsTr("This only removes the PC from the launcher. Pairing and running games are unaffected. Discovery may add it again.")
        confirmText: qsTr("Remove PC")
        onAccepted: {
            const ep = win.endpoint;
            if (win.launcherActions && backend.savedPcs()[ep] !== undefined) {
                if (!win.launcherActions.forgetPc(ep))
                    win.note = qsTr("Could not start the removal request.");
            } else {
                if (!win.launcherActions) backend.forgetPc(ep);
                win.removePc(ep);
            }
        }
    }
    AddPcDialog {
        id: address
        objectName: "addPcDialog"
        validEndpoint: ep => backend.validEndpoint(ep)
        onEditRequested: field => win.editField(field, true)
        onSubmitted: ep => {
            // Preserve an already discovered PC's friendly name on manual retry.
            if (!pcs.contains(ep)) win.candidate(ep, ep);
            win.checkPc(ep);
        }
    }
    NavigableDialog {
        id: segue
        objectName: "gameActionSegue"
        property bool quitting: false
        property string appId
        property string appName
        property string stage
        property url cover
        property var warnings: []
        property bool stopping: false
        closePolicy: Popup.NoAutoClose
        width: Overlay.overlay.width
        height: Overlay.overlay.height
        padding: 0
        topPadding: 0
        header: null
        footer: null
        background: Washi {
        }
        tabNavigation: false
        onOpened: if (!quitting) contentItem.forceActiveFocus()
        function handlePadAction(action) { return quitting; }
        function stop() {
            if (!quitting && !stopping) {
                stopping = true;
                backend.disconnectLocal();
            }
        }
        contentItem: Item {
            Keys.onEscapePressed: segue.stop()
            ConsoleBackdrop { anchors.fill: parent; artwork: segue.cover; reducedMotion: win.reducedMotion; opacity: 0.22 }
            GameActionView {
                anchors.fill: parent
                largeLayout: windowMode.fullscreen
                reducedMotion: win.reducedMotion
                appName: segue.appName
                artwork: segue.cover
                warningText: segue.stopping ? "" : segue.warnings.join("\n\n")
                status: segue.stopping ? qsTr("Disconnecting locally…") : segue.stage
                compactStatus: status
                disconnectHint: segue.quitting ? "" : qsTr("Tip: Press %1 to disconnect your session").arg(win.gamepadConnected ? "Start+Select+LB+RB" : "Ctrl+Alt+Shift+Q")
                showSpinner: segue.visible && (segue.quitting || !spinDelay.running)
            }
            Timer { id: spinDelay; interval: 100; running: segue.visible && !segue.quitting }
        }
    }
    NavigableDialog {
        id: pairing
        objectName: "pairing"
        property string pin: ""
        property string qr: ""
        property int qrSide: 0
        onPinChanged: {
            qrExpiry.stop();
            qr = "";
        }
        Timer { id: qrExpiry; interval: 120000; onTriggered: pairing.qr = "" }
        property string failure: ""
        property bool cancelling: false
        title: qsTr("Pair PC")
        width: Math.min(win.width - 40, Style.px(720, win))
        closePolicy: win.task ? Popup.NoAutoClose : Popup.CloseOnEscape
        function cancel() {
            if (cancelling) return;
            if (win.task === "pair") {
                cancelling = true;
                pin = "";
                backend.cancelPair();
            } else reject();
        }
        function handlePadAction(action) {
            if (action !== "back") return false;
            cancel();
            return true;
        }
        contentItem: ColumnLayout {
            spacing: Style.px(16, win)
            ConsoleText {
                Layout.fillWidth: true
                text: win.endpoint
                role: "secondary"; textFormat: Text.PlainText
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideMiddle
            }
            ConsoleText {
                Layout.fillWidth: true
                objectName: "pairInstructions"
                visible: !!pairing.pin
                wrapMode: Text.Wrap
                horizontalAlignment: Text.AlignHCenter
                text: pairing.qr ? qsTr("Enter the PIN on your PC or scan with your phone.")
                                 : qsTr("Enter this PIN on the PC’s pairing page.")
            }
            RowLayout {
                visible: !!pairing.pin
                Layout.alignment: Qt.AlignHCenter
                spacing: Style.px(32, win)
                ConsoleText {
                    objectName: "pairPin"
                    role: "display"
                    font.pixelSize: Style.typePx(64, win); font.letterSpacing: Style.px(10, win)
                    color: TsukiTheme.accent; textFormat: Text.PlainText
                    text: pairing.pin
                }
                Canvas {
                    id: pairingCode
                    objectName: "pairQr"
                    visible: !!pairing.qr
                    readonly property string modules: pairing.qr
                    readonly property int cells: pairing.qrSide + 8
                    readonly property int scalePx: Math.max(2, Math.floor(Style.px(240, win) / cells))
                    Layout.preferredWidth: cells * scalePx
                    Layout.preferredHeight: cells * scalePx
                    smooth: false
                    Accessible.name: qsTr("Scan to approve pairing in Amaterasu")
                    onModulesChanged: requestPaint()
                    onScalePxChanged: requestPaint()
                    onPaint: {
                        const ctx = getContext("2d");
                        ctx.fillStyle = "white";
                        ctx.fillRect(0, 0, width, height);
                        // Integral modules and a four-module quiet zone on every side.
                        ctx.fillStyle = "black";
                        const side = pairing.qrSide;
                        for (let i = 0; i < modules.length; ++i)
                            if (modules[i] === "1")
                                ctx.fillRect((4 + i % side) * scalePx,
                                             (4 + Math.floor(i / side)) * scalePx, scalePx, scalePx);
                    }
                }
            }
            ConsoleText {
                Layout.fillWidth: true
                visible: win.task === "pair" || !!pairing.failure
                wrapMode: Text.Wrap
                color: pairing.failure ? TsukiTheme.error : TsukiTheme.muted
                text: pairing.failure || (pairing.cancelling ? qsTr("Cancelling…") : win.note)
                textFormat: Text.PlainText
                horizontalAlignment: Text.AlignHCenter
            }
            ConsoleButton {
                id: cancelPairing
                objectName: "cancelPairing"
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: Style.px(8, win)
                text: pairing.failure ? qsTr("Close") : qsTr("Cancel")
                onClicked: pairing.cancel()
                Keys.onEscapePressed: pairing.cancel()
            }
        }
        onClosed: {
            pin = "";
            if (!cli.active && (failure || cancelling)) win.note = "";
        }
        onRejected: if (cli.phase === "pair" && !win.task)
            Qt.callLater(cli.showResult, false, qsTr("Pairing was cancelled."))
        onOpened: {
            pin = ""; failure = ""; cancelling = false;
            cancelPairing.forceActiveFocus();
            win.note = qsTr("Contacting PC…");
            if (!win.run("pair", [])) {
                failure = win.note || qsTr("Pairing failed.");
                if (cli.active) { close(); cli.showResult(false, failure); }
            }
        }
    }
    component PromptButton: Ui.Button {
        id: actionButton
        theme: TsukiTheme
        font.family: theme.face
        font.pixelSize: Style.typeSize("secondary", Window.window)
        font.weight: Font.Medium
        focusVisible: activeFocus && !LauncherNavigation.pointer
        implicitWidth: Math.max(Style.px(112, Window.window), implicitContentWidth + leftPadding + rightPadding)
        implicitHeight: Math.max(Style.px(46, Window.window), implicitContentHeight + topPadding + bottomPadding)
        background: Rectangle {
            radius: TsukiTheme.radius
            color: actionButton.down ? TsukiTheme.selection : actionButton.hovered ? TsukiTheme.hover :
                   actionButton.focusVisible ? TsukiTheme.raised : TsukiTheme.panel
            border.width: actionButton.focusVisible ? 2 : 1
            border.color: actionButton.focusVisible ? TsukiTheme.focus : TsukiTheme.outline
        }
    }
    component Confirmation: NavigableDialog {
        id: prompt
        required property string confirmText
        property string message: ""
        width: Math.min(Style.px(message ? 560 : 440, win), win.width - Style.px(32, win))
        padding: Style.px(28, win)
        topPadding: padding
        header: null
        footer: null
        background: Rectangle {
            color: TsukiTheme.surface
            radius: TsukiTheme.radius
            border.color: TsukiTheme.line
        }
        contentItem: ColumnLayout {
            spacing: Style.px(10, win)
            ConsoleText {
                Layout.fillWidth: true
                text: prompt.title
                textFormat: Text.PlainText
                font.family: TsukiTheme.face
                font.pixelSize: Style.typePx(25, win)
                font.weight: Font.DemiBold
                wrapMode: Text.Wrap
            }
            ConsoleText {
                Layout.fillWidth: true
                visible: text.length > 0
                text: prompt.message
                textFormat: Text.PlainText
                role: "secondary"
                color: TsukiTheme.muted
                wrapMode: Text.Wrap
            }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                Layout.topMargin: Style.px(16, win)
                spacing: Style.px(12, win)
                PromptButton {
                    id: cancel
                    text: qsTr("Cancel")
                    KeyNavigation.right: confirm
                    onClicked: prompt.reject()
                }
                PromptButton {
                    id: confirm
                    text: prompt.confirmText
                    onClicked: prompt.accept()
                }
            }
        }
        onOpened: cancel.forceActiveFocus(Qt.TabFocusReason)
        function handlePadAction(action) {
            if (action === "back") reject();
            else if (action === "confirm") { if (confirm.activeFocus) accept(); else reject(); }
            else if (["left", "right", "up", "down"].includes(action))
                (confirm.activeFocus ? cancel : confirm).forceActiveFocus(Qt.TabFocusReason);
            return true;
        }
    }
    Confirmation {
        id: quitHostSession
        objectName: "quitHostSession"
        property string appId: ""
        property string appName: ""
        property var action: null
        title: qsTr("Quit host game?")
        message: appName ? qsTr("This closes %1 on the host and ends the stream.").arg(appName) :
                           qsTr("This closes the game on the host and ends the stream.")
        confirmText: qsTr("Quit host game")
        onAccepted: {
            if (!win.quitHost(appId, action) && cli.active)
                cli.showResult(false, win.note || qsTr("Could not quit the host game."));
        }
        onRejected: if (cli.active) cli.showResult(false, qsTr("No quit request was sent."))
    }
    LibraryDetails {
        id: details
        objectName: "gameDetails"
        parent: libraryPage
        game: apps.indexOfApp(win.detailId) >= 0 ? apps.get(apps.indexOfApp(win.detailId)) : null
        hostName: win.hostName
        directId: win.directId
        demo: win.demoSelected
        onQuitSessionRequested: {
            close();
            win.confirmHostQuit(win.detailId);
        }
        sleepAvailable: win.pcInfo.sleep === true
        streamWidth: modeRows.streamWidth; streamHeight: modeRows.streamHeight; fps: modeRows.fps
        kbps: rate.value; hdr: pq.enabled && pq.checked
        property bool settingsAfterClose: false
        hosted: win.hosted
        launchModel: win.actionsFor(win.detailId)
        onLaunchAction: action => {
            close();
            if (action.settings) backend.plugins.showSettings(action.settings);
            else win.play(win.detailId, action.choice);
        }
        onPlayRequested: { close(); win.play(win.detailId); }
        onDirectRequested: {
            backend.setDirect(win.directId === win.detailId ? "" : win.detailId);
            win.directId = backend.directApp();
        }
        onHideRequested: {
            backend.setHidden(win.detailId, !game.hidden);
            close();
            win.rebuild(win.detailId);
        }
        onSettingsRequested: { settingsAfterClose = true; close(); }
        onClosed: if (settingsAfterClose) {
            settingsAfterClose = false;
            win.category = 0;
            Qt.callLater(win.navigate, "settings");
        }
        onSleepRequested: { close(); sleepPc.open(); }
    }
    QtObject {
        id: pace
        property int value: 0
        readonly property int from: 0
        readonly property int to: 9999
        readonly property int stepSize: 50
        function formatValue(n) {
            return n === 0 ? qsTr("Host automatic") : qsTr("%1 Mbps").arg(n);
        }
        function settingsCommitted(n) {
            value = Math.max(0, Math.min(9999, Math.round(n)));
            win.saveVideo();
        }
    }
    CalibrationWizard {
        id: calibrationWizard
        bridge: backend.calibration || null
        onProfileSaved: function (ep) {
            if (ep === win.endpoint)
                win.restoreVideoProfile(ep);
            win.note = qsTr("PyroWave profile saved for %1.").arg(ep);
        }
    }
    BitrateIntent {
        id: rate
        streamWidth: modeRows.streamWidth
        streamHeight: modeRows.streamHeight
        fps: modeRows.fps
        codec: win.requestedCodec
        hdr: pq.enabled && pq.checked
        onSettingsCommitted: function (kbps) {
            manualKbps = clamp(kbps);
            win.saveVideo();
        }
    }
    ConsoleValueEditor {
        id: bitrateEditor
        parent: Overlay.overlay
    }
    Confirmation {
        id: quitDialog
        title: qsTr("Quit Tsuki?")
        confirmText: qsTr("Quit Tsuki")
        onAccepted: { win.allowClose = true; win.close(); }
    }
}
