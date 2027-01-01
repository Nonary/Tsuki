import QtQuick
import QtTest
import ".."

// Exercise the production pages through keys and hit targets. Each scenario
// starts with its own window and offline services, independent of runner order.
TestCase {
    name: "LauncherPages"
    when: windowShown

    Component {
        id: fixture
        LauncherMocks {
            property alias window: shell
            Main {
                id: shell
                launcherPreferences: prefs
                launcherUpdates: releaseCheck
            }
        }
    }
    property var services
    readonly property var shell: services ? services.window : null
    function test_pluginPadNavigation() {
        shell.openBuiltInSettings("plugins");
        const browser = control("pluginBrowser");
        tryCompare(browser, "opened", true);
        browser.listRequested(false);
        tryCompare(control("pluginTabInstalled"), "activeFocus", true);
        keyClick(shell.routePadButton("standard", "down"));
        tryCompare(control("automaticPluginUpdates"), "activeFocus", true);
        keyClick(shell.routePadButton("standard", "up"));
        tryCompare(control("pluginTabInstalled"), "activeFocus", true);
        for (const tab of ["Available", "Core", "Repositories", "Installed"]) {
            shell.routePadButton("standard", "r");
            tryCompare(control("pluginTab" + tab), "activeFocus", true);
        }
        shell.routePadButton("standard", "l");
        tryCompare(control("pluginTabRepositories"), "activeFocus", true);
    }
    function init() {
        LauncherNavigation.inputMethod = "keyboard";
        services = createTemporaryObject(fixture, this);
        verify(services !== null);
        shell.requestActivate();
        tryCompare(shell, "active", true);
    }
    function control(name) {
        // Repeater delegates belong to the popup's visual tree.
        const item = findChild(shell, name) || findChild(findChild(shell, "gameDetails").contentItem, name);
        verify(item !== null, "Missing control: " + name);
        return item;
    }
    function click(item) {
        verify(item.visible && item.enabled);
        mouseClick(item, item.width / 2, item.height / 2);
    }
    function game(id, name, running) {
        return {appid: id, name, running, hidden: false, boxart: ""};
    }
    function test_hosted_exit_preserves_only_actual_failures() {
        shell.cliRequest = {serviceEndpoint: "127.0.0.1:48089"};
        verify(shell.hosted);
        shell.browse(shell.cliRequest.serviceEndpoint);
        services.backend.snapshot("PC", [game("42", "Game", false)], "42");
        services.backend.done(true);
        shell.task = "stream";
        shell.note = "Media connection failed";
        services.backend.done(false);
        compare(shell.task, "refresh-library");
        services.backend.done(true);
        compare(shell.note, "Media connection failed");

        shell.task = "stream";
        services.backend.done(true);
        compare(shell.task, "refresh-library");
        services.backend.done(true);
        compare(shell.note, "");

        shell.cliRequest = {};
        shell.task = "stream";
        services.backend.done(true);
        services.backend.done(true);
        compare(shell.note, "Viewer closed. No host quit was requested.");
    }

    function test_worker_navigation_uses_stable_page_ids() {
        // A different order must change navigation without changing which
        // settings or actions are associated with each ID.
        shell.launcherLayout = {
            sections: [2, 0, 1], attached: [0, 1, 2], detached: [2, 0],
            categories: [0, 5, 1, 2, 3, 4, 6, 7, 8],
            modes: [0, 1, 2, 2, 2, 2, 0, 1, 0, 0, 1, 0, 2, 2, 2, 2, 2, 2]
        };
        wait(0); // let the header repeater replace its initial delegates
        shell.focusNavigation();
        tryVerify(() => shell.activeFocusItem?.objectName === "pcsTab");
        compare(shell.activeFocusItem.index, 1);
        shell.cycle(1);
        tryCompare(shell, "route", "settings");
        shell.stepCategory(1);
        compare(shell.category, 5);
        compare(control("settingsCategoryList").currentItem.text, "Diagnostics");
        shell.hostName = "Test PC";
        shell.cycle(1);
        compare(shell.route, "pcs");
        shell.cycle(1);
        compare(shell.route, "library");
    }
    function test_manual_address_validation_and_focus() {
        const list = control("pcList"), field = control("addressField");
        tryCompare(list.footerItem, "activeFocus", true);
        keyClick(Qt.Key_Return);
        tryCompare(field, "activeFocus", true);
        for (const address of ["", "10.1.1", "10.001.2.3", "10.0.300.1", "192.0.2.1:", "192.0.2.1:0",
                               "192.0.2.1:65536", "192.0.2.1:5:9"]) {
            field.text = address;
            keyClick(Qt.Key_Return);
            verify(control("addressError").visible);
            verify(!control("connectPc").enabled);
            compare(services.backend.lastChecked, "");
        }
        const ep = "192.0.2.15:48989";
        field.text = " " + ep + " ";
        services.backend.acceptEndpoint = false;
        verify(!control("connectPc").enabled);
        services.backend.acceptEndpoint = true;
        verify(control("connectPc").enabled);
        keyClick(Qt.Key_Return);
        tryCompare(shell, "modalOpen", false);
        compare(services.backend.lastChecked, ep);
        compare(shell.pendingActivation, ep);
        tryVerify(() => list.currentItem && list.currentItem.activeFocus);
        compare(control("pcHeroTitle").text, ep);
        services.backend.availability(ep, "unavailable", "");
        compare(shell.pendingActivation, "");
        verify(control("launcherNotice").visible);
        compare(services.backend.requests, 0);
        const retry = control("pcPrimary"), instructions = control("pcInstructions");
        compare(retry.text, "Retry");
        // The error adds both a notice and a new line in the preview. Let the
        // column place the button below that line before sending pointer input.
        tryVerify(() => retry.mapToItem(instructions, 0, 0).y >= instructions.height);
        waitForPolish(control("pcsPage").parent);
        click(retry);
        compare(shell.pendingActivation, ep);
        services.backend.availability(ep, "paired", services.backend.libraryIdentity());
        compare(services.backend.command, "ui-library-v3");
        compare(services.backend.lastEndpoint, ep);
    }
    function test_scan_and_abandoned_check() {
        const ep = "192.0.2.15";
        keyClick(Qt.Key_F5);
        tryCompare(services.discovery, "scans", 1);
        compare(control("findPcs").enabled, false);
        shell.routePadButton("xbox", "north");
        compare(services.discovery.scans, 1);
        services.discovery.finished();
        verify(control("scanResult").visible);
        services.discovery.candidate(ep, "Test PC");
        shell.checkPc(ep);
        services.backend.availability("192.0.2.30", "paired", "other");
        compare(shell.pendingActivation, ep);
        compare(services.backend.lastChecked, ep);
        shell.navigate("settings");
        services.backend.availability(ep, "candidate", "");
        compare(shell.pendingActivation, "");
        compare(shell.route, "settings");
        verify(!shell.modalOpen);
        compare(services.backend.requests, 0);
    }
    function test_pairing_can_be_cancelled_before_approval() {
        const ep = "192.0.2.15", pairing = control("pairing");
        services.discovery.candidate(ep, "Test PC");
        services.backend.availability(ep, "candidate", "");
        for (const pad of [false, true]) {
            shell.activatePc(ep);
            tryCompare(pairing, "opened", true);
            verify(!control("pairInstructions").visible);
            if (pad) shell.routePadButton("xbox", "east");
            else keyClick(Qt.Key_Escape);
            tryCompare(pairing, "visible", false);
            compare(shell.task, "");
            compare(shell.note, "");
            verify(!control("launcherNotice").visible);
        }
        compare(services.backend.pairCancellations, 2);
        shell.activatePc(ep);
        tryCompare(pairing, "opened", true);
        services.backend.done(true);
        compare(services.backend.command, "ui-library-v3");
        services.backend.snapshot("Test PC", [], "");
        services.backend.done(true);
        shell.navigate("pcs");
        compare(control("pcPrimary").text, "Open library");
    }
    function test_library_recovery_never_launches_or_unhides_without_a_choice() {
        const backend = services.backend, host = "192.0.2.16";
        const gameList = [game("12", "Retained title", false)];
        backend.directId = "12";
        shell.browse(host);
        backend.done(false);
        const recover = control("libraryRecover");
        tryCompare(recover, "activeFocus", true);
        compare(recover.text, "Retry");
        keyClick(Qt.Key_Return);
        compare(backend.requests, 2);
        compare(backend.lastEndpoint, host);
        backend.snapshot("Studio", gameList, "12");
        backend.done(true);
        compare(backend.requests, 2);
        tryCompare(control("allGamesShelf"), "activeFocus", true);
        verify(!control("gamePreviewArt").visible);
        verify(!control("gameSearch").visible);
        verify(!control("recentShelf").visible);

        backend.directId = "";
        backend.hiddenIds = ["12"];
        shell.browse(host);
        backend.snapshot("Studio", gameList, "");
        backend.done(true);
        tryCompare(recover, "activeFocus", true);
        compare(recover.text, "View All Apps");
        compare(control("allGamesShelf").count, 0);
        keyClick(Qt.Key_Return);
        tryCompare(control("allGamesShelf"), "activeFocus", true);
        compare(control("allGamesShelf").currentApp().hidden, true);
        compare(backend.hiddenIds, ["12"]);
        compare(backend.requests, 3);
    }
    function test_last_cover_visible_after_resize() {
        const games = [];
        for (let i = 1; i <= 14; ++i) games.push(game(String(i), "Title " + i, false));
        services.backend.recentlyPlayed = ["1", "2"];
        shell.browse("192.0.2.16");
        services.backend.snapshot("Studio", games, "14");
        services.backend.done(true);
        const all = control("allGamesShelf");
        tryCompare(all, "activeFocus", true);
        for (const size of [[640, 480], [960, 540], [1536, 864], [1280, 720]]) {
            shell.width = size[0];
            shell.height = size[1];
            waitForPolish(shell.contentItem);
            tryVerify(() => {
                if (!all.currentItem || shell.width !== size[0] || shell.height !== size[1]) return false;
                const left = all.currentItem.mapToItem(all, 0, 0).x;
                return left >= -1 && left + all.currentItem.width <= all.width + 1;
            });
            compare(all.currentApp().appid, "14");
        }
        keyClick(Qt.Key_Home);
        tryCompare(all, "currentIndex", 0);
        keyClick(Qt.Key_End);
        tryCompare(all, "currentIndex", 13);
    }
    function test_library_view_keeps_original_name_and_clears_alias_roles() {
        const backend = services.backend;
        shell.browse("192.0.2.17");
        const original = game("2", "Night Flight", false);
        const decorated = Object.assign({}, original, {
            libraryView: {alias: "<b>Orbit</b>", order: -7, visible: true}
        });
        const filtered = Object.assign(game("3", "Extra", false), {
            libraryView: {alias: "", order: 1, visible: false}
        });
        backend.snapshot("Studio", [game("1", "First", false), decorated, filtered], "2");
        backend.done(true);
        const all = control("allGamesShelf"), field = control("gameSearch");
        const matches = control("matchingGamesShelf"), alias = control("contributedGameTitle");
        const title = control("selectedGameTitle");
        tryCompare(all, "count", 2);
        compare(all.currentIndex, 0);
        compare(title.text, original.name);
        compare(alias.text, "Plugin alias: <b>Orbit</b>");
        compare(alias.textFormat, Text.PlainText);
        field.text = "orbit";
        tryCompare(matches, "count", 1);
        compare(matches.currentApp().appid, "2");
        compare(title.text, original.name);
        field.text = "flight";
        compare(matches.count, 1);
        field.text = "extra";
        compare(matches.count, 0);
        field.text = "";
        shell.allApps = true;
        shell.rebuild("2");
        compare(all.count, 3);
        compare(all.currentIndex, 1);
        verify(!alias.visible);
        shell.allApps = false;
        shell.rebuild("2");
        verify(alias.visible);
        // Matching IDs and row count exercise ListModel.set instead of clear.
        shell.refreshLibrary();
        backend.snapshot("Studio", [original, game("1", "First", false)], "2");
        backend.done(true);
        compare(title.text, original.name);
        verify(!alias.visible);
        compare(all.currentApp().contributedTitle, "");
        shell.play(all.currentApp().appid);
        compare(backend.lastArgs.slice(0, 2), ["2", "--launch"]);
    }
    function test_library_search_filters_visible_games_and_preserves_selection() {
        const backend = services.backend;
        backend.hiddenIds = ["2"];
        shell.browse("192.0.2.17");
        backend.snapshot("Studio", [game("1", "Orbit", false), game("2", "Blue Night", false),
                                    game("4294967294", "Night in Blue", true)], "1");
        backend.done(true);
        const all = control("allGamesShelf"), matches = control("matchingGamesShelf");
        const field = control("gameSearch");
        tryCompare(all, "activeFocus", true);
        keyClick(Qt.Key_F, Qt.ControlModifier);
        tryCompare(field, "activeFocus", true);
        field.text = " BLUE   niGHt ";
        tryCompare(matches, "count", 1);
        compare(matches.currentApp().appid, "4294967294");
        verify(!control("footerOptions").visible);
        compare(control("selectedGameContext").text, "Running on Studio");
        field.text = "absent";
        compare(matches.count, 0);
        verify(control("noMatchingGames").visible);
        keyClick(Qt.Key_Delete);
        compare(shell.modalOpen, false);
        keyClick(Qt.Key_Escape);
        tryCompare(all, "activeFocus", true);
        compare(field.text, "");
        compare(all.currentApp().appid, "1");
        keyClick(Qt.Key_F, Qt.ControlModifier);
        field.text = "night";
        keyClick(Qt.Key_Return);
        tryCompare(matches, "activeFocus", true);
        keyClick(Qt.Key_Menu);
        tryCompare(control("gameDetails"), "opened", true);
        compare(control("gameDetails").game.appid, "4294967294");
        keyClick(Qt.Key_Escape);
        tryCompare(matches, "activeFocus", true);
        keyClick(Qt.Key_Return);
        compare(backend.command, "stream");
        compare(backend.lastArgs.slice(0, 2), ["4294967294", "--resume"]);
    }
    function test_search_controller_keyboard_commit_and_back() {
        shell.browse("192.0.2.17");
        services.backend.snapshot("Studio", [game("1", "Orbit", false), game("2", "Drift", false)], "1");
        services.backend.done(true);
        tryCompare(control("allGamesShelf"), "activeFocus", true);
        keyClick(shell.routePadButton("xbox", "up"));
        tryCompare(control("gameSearch"), "activeFocus", true);
        keyClick(shell.routePadButton("xbox", "south"));
        const keyboard = control("consoleKeyboard");
        tryCompare(keyboard, "opened", true);
        control("keyboardDraft").text = "drift";
        keyboard.commit();
        tryCompare(control("matchingGamesShelf"), "activeFocus", true);
        compare(control("selectedGameTitle").text, "Drift");
        shell.routePadButton("xbox", "east");
        tryCompare(control("allGamesShelf"), "activeFocus", true);
        compare(control("selectedGameTitle").text, "Orbit");
    }
    function test_activate_while_checking_pairs_without_second_click() {
        const ep = "192.0.2.62";
        services.discovery.candidate(ep, "Studio");
        shell.activatePc(ep);
        compare(services.backend.lastChecked, ep);
        compare(shell.route, "pcs");
        services.backend.availability(ep, "candidate", "");
        tryCompare(control("pairing"), "opened", true);
        compare(shell.task, "pair");
    }
    function test_demo_launches_local_backend_and_returns_without_a_host() {
        const pcs = control("pcList");
        compare(pcs.count, 0);
        services.prefs.testMode = true;
        tryCompare(pcs, "count", 1);
        compare(pcs.model.get(0).status, "paired");
        compare(pcs.model.get(0).label, "Demo PC");
        pcs.currentIndex = 0;
        pcs.forceLayout();
        pcs.currentItem.forceActiveFocus();
        keyClick(Qt.Key_Return);
        tryCompare(shell, "route", "library");
        compare(shell.endpoint, "");
        compare(control("selectedGameTitle").text, "Test Stream");
        tryCompare(control("allGamesShelf"), "activeFocus", true);
        keyClick(Qt.Key_Return);
        tryCompare(shell, "task", "demo-video");
        compare(services.backend.command, "demo-video");
        compare(services.backend.lastEndpoint, "");
        verify(shell.sessionHidden);
        services.backend.done(true);
        compare(shell.sessionHidden, false);
        compare(shell.route, "library");
        compare(control("footerConfirm").text, "Play");
        compare(services.backend.requests, 1);
        compare(services.backend.lastChecked, "");
        services.prefs.testMode = false;
        tryCompare(pcs, "count", 0);
        compare(shell.route, "pcs");
    }
    function test_launch_handoff() {
        shell.browse("192.0.2.61");
        services.backend.snapshot("PC", [game("42", "Metaphor", false)], "42");
        services.backend.done(true);
        shell.showFullScreen();
        verify(shell.play("42"));
        const hero = control("gameActionView");
        tryCompare(hero, "visible", true);
        compare(hero.largeLayout, true);
        compare(control("launchTitle").text, "Metaphor");
        const banner = findChild(control("fullscreenLaunchView"), "launchWarningBanner");
        compare(banner.visible, false);
        services.backend.launchWarning("vrr-fixed-ullm");
        tryCompare(banner, "visible", true);
        compare(control("fullscreenLaunchView").warningText, "VRR is unavailable for this session. Using fixed refresh with Ultra Low Latency.");
        services.artwork.ready("7", "unrelated.png");
        compare(hero.artwork.toString(), "");
        const art = Qt.resolvedUrl("covers/orbit-relay.svg").toString();
        services.artwork.ready("42", art);
        tryCompare(control("launchArtwork"), "status", Image.Ready);
        services.backend.streamConnected();
        compare(shell.visible, false);
        services.backend.done(true);
        tryCompare(shell, "visible", true);
        compare(services.backend.command, "refresh-library");
        services.backend.snapshot("PC", [game("42", "Metaphor", true)], "42");
        services.backend.done(true);
        shell.showNormal();
        verify(shell.play("42"));
        compare(hero.warningText, "");
        compare(hero.largeLayout, false);
        compare(hero.artwork.toString(), art);
        services.backend.done(false);
    }
    function test_ullm_rate_warning_data() {
        return [
            {tag: "resume", fps: 116, code: "120 120 116 1 1", intro: "Resuming at 120 FPS on a 120 Hz display.", advice: "use your selected 116 FPS."},
            {tag: "custom below refresh", fps: 130, code: "144 144 130 1 1", intro: "Resuming at 144 FPS on a 144 Hz display.", advice: "use your selected 130 FPS."},
            {tag: "custom at refresh", fps: 144, code: "144 144 144 0 1", intro: "Streaming at 144 FPS on a 144 Hz display.", advice: "Try 138 FPS."},
            {tag: "resume above refresh", fps: 165, code: "240 165 165 1 0", intro: "Resuming at 240 FPS on a 165 Hz display.", advice: "Select 157 FPS and start a new session."}
        ];
    }
    function test_ullm_rate_warning(data) {
        const ep = "192.0.2.61", backend = services.backend;
        backend.profiles[ep] = {fps: data.fps, fpsPreset: "custom", ultraLowLatency: true, vsync: true};
        backend.vrrSettings[ep] = "1,1000,9950,120,500,1";
        shell.browse(ep);
        backend.snapshot("PC", [game("42", "Game", data.intro.startsWith("Resuming"))], "42");
        backend.done(true);
        verify(shell.play("42"));
        verify(backend.lastArgs.includes("--mode=1280x720x" + data.fps));
        backend.launchWarning("ullm-rate " + data.code);
        const message = control("gameActionView").warningText;
        verify(message.startsWith(data.intro), message);
        verify(message.includes(data.code.endsWith("1") ? "VRR stays on" : "VRR and Ultra Low Latency are off"), message);
        verify(message.endsWith(data.advice), message);
        compare(backend.profiles[ep].fps, data.fps);
        compare(backend.profiles[ep].fpsPreset, "custom");
        backend.done(false);
    }
    function test_catalog_refresh_does_not_block_stream() {
        shell.browse("192.0.2.61");
        services.backend.snapshot("PC", [game("42", "Test", false)], "42");
        services.backend.done(true);
        const manager = services.backend.plugins;
        manager.run("refresh", ["streaming:collection"]);
        verify(manager.busy);
        verify(shell.play("42"));
        compare(services.backend.command, "stream");
        verify(manager.busy); // Stream launch didn't cancel the separate operation either.
        services.backend.done(false);
    }
    function test_pair_error_stays_visible() {
        const ep = "192.0.2.61";
        services.discovery.candidate(ep, "Studio");
        services.backend.availability(ep, "candidate", "");
        shell.activatePc(ep);
        const dialog = control("pairing");
        tryCompare(dialog, "opened", true);
        services.backend.pairingPin("1234");
        compare(control("pairQr").visible, false);
        services.backend.pairingQr("10".repeat(1012) + "1", 45);
        tryCompare(control("pairQr"), "visible", true);
        compare(control("pairPin").text, "1234");
        verify(control("pairPin").visible);
        services.backend.message("Host rejected the request");
        services.backend.done(false);
        compare(dialog.opened, true);
        compare(dialog.failure, "Host rejected the request");
        compare(dialog.qr, "");
        tryCompare(control("cancelPairing"), "activeFocus", true);
        compare(dialog.pin, "");
        keyClick(Qt.Key_Return);
        tryCompare(dialog, "visible", false);
    }
    function test_restricted_scene_routes_application_controls_to_tsuki() {
        services.prefs.restrictedScene = true;
        shell.navigate("settings");
        tryCompare(control("settingsCategoryList").currentItem, "activeFocus", true);
        shell.stepCategory(shell.categories.indexOf("Diagnostics"));
        verify(!control("sandboxCorePluginsToggle").visible);
        compare(shell.rowList().map(item => item.objectName), ["testModeToggle", "providerDisclosure"]);
        control("providerDisclosure").expanded = true;
        verify(control("providerInventory").visible && !control("activePluginSummary").visible);
        shell.stepCategory(2);
        verify(!control("launcherUpdate").visible);
        shell.stepCategory(1);
        verify(!control("pluginSettings").visible);
        shell.enterRows();
        tryCompare(control("trustedPluginSettings"), "activeFocus", true);
    }
    function test_diagnostics_controls_core_isolation_only_after_restart() {
        shell.navigate("settings");
        tryCompare(control("settingsCategoryList").currentItem, "activeFocus", true);
        shell.stepCategory(shell.categories.indexOf("Diagnostics"));
        verify(!findChild(shell, "sandboxedPluginsToggle"));
        verify(!control("pluginGuestAdminToggle").visible && !control("pluginGpu").visible);
        shell.enterRows();
        tryCompare(control("testModeToggle"), "activeFocus", true);
        const core = control("sandboxCorePluginsToggle");
        keyClick(Qt.Key_Down);
        tryCompare(core, "activeFocus", true);
        verify(core.checked && !core.pending);
        keyClick(Qt.Key_Return);
        tryCompare(services.prefs, "sandboxCorePlugins", false);
        verify(core.pending && services.prefs.activeCoreSandbox);
        verify(core.description.includes("Restart") && core.description.includes("full client access"));
        compare(services.prefs.pluginGuestAdmin, false);
        compare(services.prefs.pluginGpu, "");
        services.prefs.activeCoreSandbox = false;
        verify(!core.pending);
        keyClick(Qt.Key_Return);
        tryCompare(services.prefs, "sandboxCorePlugins", true);
        verify(core.pending && !services.prefs.activeCoreSandbox);
        keyClick(Qt.Key_Down);
        tryVerify(() => !core.activeFocus);
    }
    function test_providers_are_read_only_diagnostics() {
        const manager = services.backend.plugins;
        manager.initial = {installed: [], available: [], repositories: [],
                           providers: [{id: "core.test", name: "Test decoder", contract: "video.decode"}]};
        shell.navigate("settings");
        tryCompare(control("settingsCategoryList").currentItem, "activeFocus", true);
        shell.stepCategory(shell.categories.indexOf("Diagnostics"));
        const disclosure = control("providerDisclosure"), inventory = control("providerInventory");
        verify(!inventory.visible);
        compare(manager.calls.length, 0);
        disclosure.forceActiveFocus();
        keyClick(Qt.Key_Return);
        tryCompare(manager, "loaded", true);
        compare(manager.calls.length, 1);
        compare(manager.calls[0].action, "state");
        function label(parent, text) {
            for (const child of parent.children) {
                if (child.text === text) return child;
                const found = child.children && label(child, text);
                if (found) return found;
            }
            return null;
        }
        tryVerify(() => inventory.visible && label(inventory, "Test decoder") !== null);
        verify(!label(inventory, "Test decoder").activeFocusOnTab);
        verify(!shell.rowList().includes(label(inventory, "Test decoder")));
        services.backend.activePluginIds = ["studio.dusk"];
        services.backend.activePluginNames = ["Dusk at startup"];
        tryVerify(() => label(inventory, "External plugins in use: Dusk at startup (studio.dusk)") !== null);
        keyClick(Qt.Key_Return);
        tryCompare(inventory, "visible", false);
        compare(manager.installed.length, 0);
        compare(services.backend.requests, 0);
    }
    function test_stream_defaults_before_selecting_pc() {
        shell.navigate("settings");
        const size = shell.settingGroups()[0][0];
        verify(size.enabled);
        verify(shell.settingGroups()[0][4].enabled); // bitrate
        function choose(width) { size.activated(size.model.findIndex(r => r.w === width)); }
        choose(1920);
        compare(services.backend.profiles[""].width, 1920);
        shell.selectHost("192.0.2.60");
        verify(size.displayText.includes("1080p"));
        choose(3840);
        services.prefs.testMode = true;
        shell.selectHost(shell.demoKey);
        compare(shell.endpoint, "");
        verify(size.displayText.includes("1080p"));
        choose(2560);
        compare(services.backend.requests, 0);
        shell.selectHost("192.0.2.60");
        verify(size.displayText.includes("4K"));
        shell.browse("192.0.2.61");
        services.backend.snapshot("PC", [game("42", "Test", false)], "42");
        services.backend.done(true);
        verify(shell.play("42"));
        verify(services.backend.lastArgs.includes("--mode=2560x1440x60"));
    }
    function test_pad_leaves_resolution_and_edits_bitrate_only_on_confirm() {
        shell.endpoint = "192.0.2.60";
        shell.gamepadConnected = true;
        shell.routePadButton("standard", "r");
        tryCompare(shell, "route", "settings");
        tryCompare(control("settingsCategoryList").currentItem, "activeFocus", true);
        const rows = shell.settingGroups()[0], size = rows[0], fps = rows[1];
        size.forceActiveFocus();
        const index = size.model.findIndex(r => r.w === 3840 && r.h === 2160);
        verify(index >= 0);
        size.activated(index);
        compare(shell.routePadButton("standard", "down"), 0);
        tryCompare(fps, "activeFocus", true);
        verify(size.displayText.includes("4K"));
        compare(services.backend.lastVideo.width, 3840);
        compare(services.backend.lastVideo.height, 2160);
        const bitrate = rows[4];
        bitrate.forceActiveFocus();
        shell.routePadButton("standard", "south");
        const editor = control("settingsValueEditor");
        tryCompare(editor, "opened", true);
        const before = bitrate.editor.value;
        keyClick(shell.routePadButton("standard", "l"));
        compare(editor.pendingValue, Math.max(bitrate.editor.from, before - 10 * bitrate.editor.stepSize));
        keyClick(shell.routePadButton("standard", "east"));
        tryCompare(editor, "visible", false);
        compare(bitrate.editor.value, before);
    }
    function pressPad(button) {
        const key = shell.routePadButton("standard", button);
        if (!key) return;
        const origin = shell.activeFocusItem;
        keyPress(key);
        if (origin === shell.activeFocusItem) keyRelease(key);
    }
    function test_controller_fullscreen_from_header_with_saved_mode() {
        services.prefs.displayMode = "fullscreen";
        shell.hide();
        shell.showLauncher();
        compare(shell.visibility, Window.FullScreen);
        shell.requestActivate();
        tryCompare(shell, "active", true);
        shell.gamepadConnected = true;
        shell.focusNavigation();
        pressPad("up");
        const button = control("launcherFullscreen");
        tryCompare(button, "activeFocus", true);
        pressPad("south");
        tryCompare(shell, "visibility", Window.Windowed);
        pressPad("south");
        tryCompare(shell, "visibility", Window.FullScreen);
        compare(services.prefs.displayMode, "fullscreen");
    }
    function test_controller_connect_and_header_exit() {
        tryCompare(control("addPcTile"), "activeFocus", true);
        shell.gamepadConnected = true;
        tryCompare(shell, "visibility", Window.FullScreen);
        pressPad("up");
        pressPad("left");
        const toggle = control("launcherFullscreen");
        compare(toggle.activeFocus, true);
        compare(toggle.text, "Exit fullscreen");
        compare(control("footerConfirm").text, toggle.text);
        pressPad("south");
        tryCompare(shell, "visibility", Window.Windowed);
        shell.gamepadConnected = false;
        shell.gamepadConnected = true;
        compare(shell.visibility, Window.Windowed);
        compare(services.prefs.displayMode, "windowed");
        pressPad("down");
        compare(control("findPcs").activeFocus, true);
    }
    function test_controller_scan_and_notice() {
        services.prefs.controllerFullscreen = false;
        shell.gamepadConnected = true;
        tryCompare(control("addPcTile"), "activeFocus", true);
        compare(shell.visibility, Window.Windowed);
        pressPad("right");
        const scan = control("findPcs");
        compare(scan.activeFocus, true);
        compare(control("footerConfirm").text, scan.text);
        pressPad("south");
        compare(services.discovery.scans, 1);
        compare(control("addPcTile").activeFocus, true);
        pressPad("right");
        compare(control("addPcTile").activeFocus, true);
        services.discovery.finished();
        services.discovery.candidate("192.0.2.11", "Studio");
        tryVerify(() => control("pcList").currentItem?.activeFocus);
        shell.note = "Host unavailable";
        pressPad("down");
        compare(control("dismissNotice").activeFocus, true);
        compare(control("footerConfirm").text, "Dismiss");
        pressPad("south");
        compare(shell.note, "");
        compare(control("pcList").currentItem.activeFocus, true);
        pressPad("right");
        pressPad("right");
        compare(scan.activeFocus, true);
        pressPad("up");
        compare(control("launcherFullscreen").activeFocus, true);
    }
    function test_controller_failed_library_notice() {
        shell.gamepadConnected = true;
        shell.browse("192.0.2.17");
        services.backend.message("PC unavailable");
        services.backend.done(false);
        tryCompare(control("libraryRecover"), "activeFocus", true);
        pressPad("down");
        compare(control("emptyLibraryChoosePc").activeFocus, true);
        pressPad("down");
        compare(control("dismissNotice").activeFocus, true);
        pressPad("south");
        compare(shell.note, "");
        compare(control("libraryRecover").activeFocus, true);
        compare(services.backend.requests, 1);
    }
    function test_controller_library_notice() {
        shell.gamepadConnected = true;
        shell.browse("192.0.2.17");
        services.backend.snapshot("Studio", [game("1", "Orbit", false)], "1");
        services.backend.done(true);
        tryCompare(control("allGamesShelf"), "activeFocus", true);
        shell.note = "Playback failed.\nTry again later.";
        pressPad("down");
        compare(control("dismissNotice").activeFocus, true);
        pressPad("left");
        compare(control("noticeDetails").activeFocus, true);
        pressPad("south");
        tryCompare(control("noticeDialog"), "opened", true);
        pressPad("east");
        tryCompare(control("noticeDetails"), "activeFocus", true);
        pressPad("right");
        pressPad("south");
        compare(shell.note, "");
        compare(control("allGamesShelf").activeFocus, true);
    }
    function test_pad_leaves_codec_after_confirm_or_cancel() {
        shell.endpoint = "192.0.2.60";
        shell.gamepadConnected = true;
        pressPad("r");
        tryCompare(shell, "route", "settings");
        tryCompare(control("settingsCategoryList").currentItem, "activeFocus", true);
        pressPad("right");
        pressPad("down");
        pressPad("down");
        const rows = shell.settingGroups()[0], codec = rows[2], chroma = rows[3], bitrate = rows[4];
        compare(shell.category, 0);
        tryCompare(codec, "activeFocus", true);
        pressPad("south");
        tryCompare(codec.popup, "opened", true);
        pressPad("down");
        pressPad("south");
        tryCompare(codec.popup, "visible", false);
        compare(codec.currentValue, "h264");
        compare(services.backend.lastVideo.codec, "h264");
        pressPad("down");
        tryCompare(chroma, "activeFocus", true);
        pressPad("up");
        tryCompare(codec, "activeFocus", true);
        pressPad("south");
        tryCompare(codec.popup, "opened", true);
        pressPad("up");
        pressPad("east");
        tryCompare(codec.popup, "visible", false);
        compare(codec.currentValue, "h264");
        pressPad("down");
        tryCompare(chroma, "activeFocus", true);
        pressPad("up");
        pressPad("south");
        pressPad("up");
        pressPad("south");
        tryCompare(codec.popup, "visible", false);
        compare(codec.currentIndex, 0);
        verify(!chroma.enabled);
        pressPad("down");
        tryCompare(bitrate, "activeFocus", true);
    }
    function test_pad_leaves_codec_opened_by_pointer() {
        shell.gamepadConnected = true;
        pressPad("r");
        tryCompare(control("settingsCategoryList").currentItem, "activeFocus", true);
        const rows = shell.settingGroups()[0], codec = rows[2], chroma = rows[3];
        shell.revealSetting(codec.settingsRowHost);
        click(codec);
        tryCompare(codec.popup, "opened", true);
        pressPad("down");
        pressPad("south");
        compare(codec.currentValue, "h264");
        pressPad("down");
        tryCompare(chroma, "activeFocus", true);
    }
    function test_pad_leaves_inline_vrr_picker_after_confirm() {
        shell.endpoint = "192.0.2.60";
        shell.gamepadConnected = true;
        pressPad("r");
        tryCompare(control("settingsCategoryList").currentItem, "activeFocus", true);
        const toggle = control("enableVrr");
        toggle.forceActiveFocus();
        pressPad("south");
        verify(toggle.checked);
        pressPad("down");
        const preset = control("vrrPreset");
        verify(preset.settingsRowHost.activeFocus);
        pressPad("south");
        tryCompare(preset.popup, "opened", true);
        pressPad("down");
        pressPad("south");
        tryCompare(preset.popup, "visible", false);
        compare(preset.currentIndex, 2);
        pressPad("down");
        tryCompare(control("vrrBuffer").settingsRowHost, "activeFocus", true);
    }
    function test_linux_diagnostics_launch_data() {
        return [{tag:"enabled", tracing:true}, {tag:"disabled", tracing:false}];
    }
    function test_linux_diagnostics_launch(data) {
        if (Qt.platform.os !== "linux") skip("Linux launch flags");
        const ep = "192.0.2.65", backend = services.backend;
        backend.profiles[ep] = {tracing:data.tracing};
        shell.browse(ep);
        backend.snapshot("PC", [game("42", "Game", false)], "42");
        backend.done(true);
        shell.restoreStreamSettings();
        verify(shell.play("42"));
        compare(backend.lastArgs.filter(arg => arg.startsWith("--trace-dir=")),
                data.tracing ? ["--trace-dir=" + backend.diagnosticsDir()] : []);
        backend.done(true);
    }
    function test_vrr_launch_request_data() {
        return [{tag:"legacy native", profile:{fps:120}, expected:116, preset:"maximum"},
                {tag:"custom native", profile:{fps:120, fpsPreset:"custom"}, expected:120, preset:"custom"},
                {tag:"legacy non-preset", profile:{fps:90}, expected:90, preset:"custom"}];
    }
    function test_vrr_launch_request(data) {
        const ep = "192.0.2.63", backend = services.backend;
        backend.profiles[ep] = data.profile;
        shell.browse(ep);
        backend.snapshot("PC", [game("42", "Game", false)], "42");
        backend.done(true);
        const toggle = control("enableVrr");
        toggle.toggle(); toggle.toggled();
        compare(backend.lastVideo.fps, data.expected);
        compare(backend.lastVideo.fpsPreset, data.preset);
        shell.restoreStreamSettings();
        verify(shell.play("42"));
        verify(backend.lastArgs.includes("--mode=1280x720x" + data.expected));
        verify(backend.lastArgs.includes("--vrr=1,8ms,9950,120,500,1"));
        backend.done(true);
    }
    function test_ultra_low_latency_request_data() {
        return [{tag:"native maximum", fps:120, preset:"maximum", expected:120},
                {tag:"previously lowered maximum", fps:116, preset:"maximum", expected:120},
                {tag:"explicit below refresh", fps:116, preset:"fixed", expected:116},
                {tag:"custom below refresh", fps:116, preset:"custom", expected:116},
                {tag:"custom at refresh", fps:120, preset:"custom", expected:120}];
    }
    function test_ultra_low_latency_request(data) {
        const ep = "192.0.2.64", backend = services.backend;
        backend.profiles[ep] = {fps:data.fps, fpsPreset:data.preset};
        backend.vrrSettings[ep] = "0,1000,9950,120,500,1";
        shell.browse(ep);
        backend.snapshot("PC", [game("42", "Game", false)], "42");
        backend.done(true);
        const ultra = control("ultraLowLatencyRow"), sync = control("vsyncRow");
        verify(ultra.enabled && !ultra.checked);
        ultra.toggle(); ultra.toggled();
        verify(backend.lastVideo.ultraLowLatency);
        compare(backend.lastVideo.fps, data.expected);
        compare(backend.lastVideo.fpsPreset, data.preset);
        shell.restoreStreamSettings();
        const fps = shell.settingGroups()[0][1];
        verify(fps.model.some(r => r.n === 120 && !r.custom));
        compare(fps.displayText, (data.preset === "custom" ? "Custom " : "") + data.expected + " FPS");
        verify(shell.play("42"));
        verify(backend.lastArgs.includes("--mode=1280x720x" + data.expected));
        verify(backend.lastArgs.includes("--ultra-low-latency"));
        verify(backend.lastArgs.includes("--vrr=0"));
        backend.done(true);
        compare(backend.command, "refresh-library");
        backend.snapshot("PC", [game("42", "Game", false)], "42");
        backend.done(true);
        sync.toggle(); sync.toggled();
        verify(!ultra.enabled && ultra.checked);
        verify(shell.play("42"));
        verify(!backend.lastArgs.some(arg => arg.startsWith("--ultra-low-latency")));
        verify(backend.lastArgs.includes("--mode=1280x720x" + data.expected));
        backend.done(true);
    }
    function test_only_vrr_moves_maximum_with_ullm_enabled() {
        const ep = "192.0.2.66", backend = services.backend;
        backend.profiles[ep] = {fps:116, fpsPreset:"maximum", ultraLowLatency:true, vsync:true};
        shell.browse(ep);
        backend.snapshot("PC", [game("42", "Game", false)], "42");
        backend.done(true);
        const fps = shell.settingGroups()[0][1], vrr = control("enableVrr");
        compare(fps.displayText, "120 FPS");
        for (const enabled of [true, false]) {
            vrr.toggle(); vrr.toggled();
            const expected = enabled ? 116 : 120;
            compare(backend.lastVideo.fps, expected);
            compare(backend.lastVideo.fpsPreset, "maximum");
            shell.restoreStreamSettings();
            compare(fps.model.some(r => r.n === 120 && !r.custom), !enabled);
            compare(fps.displayText, expected + " FPS");
            verify(control("ultraLowLatencyRow").checked);
        }
        verify(shell.play("42"));
        verify(backend.lastArgs.includes("--mode=1280x720x120"));
        verify(backend.lastArgs.includes("--vrr=0"));
        verify(backend.lastArgs.includes("--ultra-low-latency"));
        backend.done(true);
    }
    function test_demo_decoder_policy() {
        if (Qt.platform.os !== "linux" && Qt.platform.os !== "windows") return;
        const backend = services.backend;
        backend.profiles[""] = {decoder: "software", stats: true};
        services.prefs.testMode = true;
        shell.browse(shell.demoKey);
        verify(shell.play("test-stream"));
        compare(backend.command, "demo-video");
        compare(backend.lastArgs.filter(arg => arg.startsWith("--decoder=")), ["--decoder=software"]);
        verify(backend.lastArgs.includes("--stats"));
        backend.done(true);
    }
    function test_linux_presentation_data() {
        return [
            {tag: "fullscreen", mode: "fullscreen", decoder: "hardware"},
            {tag: "borderless", mode: "borderless", decoder: "software"},
            {tag: "windowed", mode: "windowed", decoder: "auto"}
        ];
    }
    function test_linux_presentation(data) {
        if (Qt.platform.os !== "linux") return;
        const ep = "192.0.2.65", backend = services.backend;
        backend.profiles[ep] = {display: data.mode, decoder: data.decoder, stats: true, vrr: false, ultraLowLatency: false};
        shell.browse(ep);
        backend.snapshot("PC", [game("42", "Game", false)], "42");
        backend.done(true);
        verify(shell.play("42"));
        verify(backend.lastArgs.includes("--presentation=" + data.mode + ",1,0"));
        compare(backend.lastArgs.filter(arg => arg.startsWith("--decoder=")), ["--decoder=" + data.decoder]);
        verify(backend.lastArgs.includes("--stats"));
        backend.done(true);
    }
    function test_retired_handoff_preferences_do_not_gate_ullm_data() {
        return [{tag: "formerly off", saved: false}, {tag: "formerly on", saved: true}];
    }
    function test_retired_handoff_preferences_do_not_gate_ullm(data) {
        const ep = "192.0.2.64", backend = services.backend;
        backend.profiles[ep] = {ultraLowLatency: true, fixedRefreshOnePending: data.saved, fixedRefreshRecovery: !data.saved};
        shell.browse(ep);
        backend.snapshot("PC", [game("42", "Game", false)], "42");
        backend.done(true);
        verify(findChild(shell, "fixedRefreshOnePendingRow") === null);
        verify(shell.play("42"));
        verify(backend.lastArgs.includes("--ultra-low-latency"));
        verify(backend.lastArgs.includes(Qt.platform.os === "linux" ? "--presentation=borderless,1,0" : "--presentation=fullscreen,1,0"));
        backend.done(true);
    }
    function test_vrr_budget_data() {
        return [{tag:"low", index:0, ms:4, goal:9900, old:500, seconds:60},
                {tag:"balanced", index:1, ms:8, goal:9950, old:1000, seconds:120},
                {tag:"smooth", index:2, ms:16, goal:9995, old:4000, seconds:300}];
    }
    function test_vrr_budget(data) {
        const backend = services.backend;
        const history = Qt.platform.os === "linux" ? 120 : data.seconds;
        const suffix = "," + data.goal + "," + history + ",500,0";
        backend.vrrSettings[""] = [1,data.old,data.goal,data.seconds,500,0].join(",");
        shell.restoreStreamSettings();
        shell.route = "settings";
        shell.category = 0;
        const preset = control("vrrPreset"), buffer = control("vrrBuffer");
        compare(preset.currentIndex, data.index);
        compare(buffer.value, data.ms);
        // Edit one row through the same controller editor users confirm.
        LauncherNavigation.inputMethod = "controller";
        buffer.settingsRowHost.forceActiveFocus();
        keyClick(Qt.Key_Return);
        const editor = control("settingsValueEditor");
        tryCompare(editor, "opened", true);
        keyClick(Qt.Key_Right);
        keyClick(Qt.Key_Return);
        tryCompare(editor, "opened", false);
        compare(preset.currentIndex, 3);
        compare(backend.vrrSettings[""], "1," + (data.ms + 1) + "ms" + suffix);
        shell.restoreStreamSettings();
        compare(buffer.value, data.ms + 1);
        compare(preset.currentIndex, 3);
        preset.currentIndex = data.index;
        preset.activated(data.index);
        compare(backend.vrrSettings[""], "1," + data.ms + "ms" + suffix);
        compare(buffer.value, data.ms);
        compare(preset.currentIndex, data.index);
    }
    function test_vrr_legacy_custom_preserves_other_settings() {
        const backend = services.backend;
        backend.vrrSettings[""] = "1,500,9900,90,750,0,1";
        shell.restoreStreamSettings();
        compare(control("vrrPreset").currentIndex, 3);
        control("vrrHistory").settingsCommitted(100);
        compare(backend.vrrSettings[""], "1,500,9900,100,750,0");
        control("vrrBuffer").settingsCommitted(12);
        compare(backend.vrrSettings[""], "1,12ms,9900,100,750,0");
        shell.restoreStreamSettings();
        compare(control("vrrBuffer").value, 12);
        compare(control("vrrPreset").currentIndex, 3);
    }
    function test_vrr_custom_launch_preserves_rate_and_low_latency_target() {
        const ep = "192.0.2.67", backend = services.backend;
        const history = Qt.platform.os === "linux" ? 120 : 60;
        const suffix = ",9900," + history + ",500,0";
        backend.profiles[ep] = {fps:157, fpsPreset:"custom"};
        backend.vrrSettings[ep] = "1,500" + suffix;
        shell.browse(ep);
        backend.snapshot("PC", [game("42", "Game", false)], "42");
        backend.done(true);
        shell.restoreStreamSettings();
        compare(control("vrrPreset").currentIndex, 0);
        compare(control("vrrBuffer").value, 4);
        control("vrrBuffer").settingsCommitted(7);
        shell.restoreStreamSettings();
        compare(control("vrrPreset").currentIndex, 3);
        verify(shell.play("42"));
        verify(backend.lastArgs.includes("--mode=1280x720x157"));
        verify(backend.lastArgs.includes("--vrr=1,7ms" + suffix));
        backend.done(true);
    }
    function test_vrr_timing_inline_with_vsync_off() {
        const backend = services.backend;
        backend.vrrSettings[""] = "0,1000,9950,120,500,1,1";
        shell.restoreStreamSettings();
        shell.route = "settings";
        shell.category = 0;
        const toggle = control("enableVrr"), sync = control("vsyncRow");
        const pace = control("framePacingRow"), judder = control("reduceJudder");
        const preset = control("vrrPreset"), target = control("vrrTarget");
        verify(toggle.visible && !preset.visible);
        verify(pace.enabled);
        toggle.toggle(); toggle.toggled();
        verify(preset.visible && judder.visible && !shell.modalOpen);
        verify(!pace.enabled);
        sync.toggle(); sync.toggled();
        verify(toggle.enabled && judder.enabled && preset.enabled);
        compare(backend.vrrSettings[""], "1,8ms,9950,120,500,1");
        const buffer = control("vrrBuffer");
        const maximum = 50;
        compare(buffer.to, maximum);
        compare(buffer.stepSize, 1);
        buffer.settingsCommitted(maximum);
        compare(backend.vrrSettings[""], "1," + maximum + "ms,9950,120,500,1");
        compare(preset.currentIndex, 3);
        const history = Qt.platform.os === "linux" ? 120 : 60;
        preset.currentIndex = 2;
        preset.activated(2);
        compare(backend.vrrSettings[""], "1,16ms,9995," + (Qt.platform.os === "linux" ? 120 : 300) + ",500,1");
        preset.currentIndex = 0;
        preset.activated(0);
        compare(backend.vrrSettings[""], "1,4ms,9900," + history + ",500,1");
        LauncherNavigation.inputMethod = "controller";
        target.settingsRowHost.forceActiveFocus();
        keyClick(Qt.Key_Return);
        const editor = control("settingsValueEditor");
        tryCompare(editor, "opened", true);
        keyClick(Qt.Key_Right);
        keyClick(Qt.Key_Return);
        tryCompare(editor, "opened", false);
        compare(preset.currentIndex, 3);
        compare(backend.vrrSettings[""], "1,4ms,9950," + history + ",500,1");
        judder.toggle(); judder.toggled();
        compare(backend.vrrSettings[""], "1,4ms,9950," + history + ",500,0");
        toggle.toggle(); toggle.toggled();
        verify(!preset.visible && !judder.visible);
        sync.toggle(); sync.toggled();
        verify(pace.enabled);
    }
    function test_keyboard_quit_cancel() {
        shell.back();
        tryVerify(() => shell.activeFocusItem?.text === "Cancel");
        const cancel = shell.activeFocusItem;
        keyClick(Qt.Key_Right);
        tryVerify(() => shell.activeFocusItem?.text === "Quit Tsuki");
        verify(cancel.x + cancel.width < shell.activeFocusItem.x);
        keyClick(Qt.Key_Escape);
        tryCompare(shell, "modalOpen", false);
        verify(shell.visible);
    }
    function test_controller_quit_focus() {
        shell.routePadButton("standard", "east");
        tryVerify(() => shell.activeFocusItem && shell.activeFocusItem.text === "Cancel");
        compare(shell.routePadButton("standard", "right"), 0);
        tryCompare(shell.activeFocusItem, "text", "Quit Tsuki");
        shell.routePadButton("standard", "left");
        tryCompare(shell.activeFocusItem, "text", "Cancel");
        shell.routePadButton("standard", "south");
        tryCompare(shell, "modalOpen", false);
        shell.routePadButton("standard", "east");
        tryVerify(() => shell.activeFocusItem && shell.activeFocusItem.text === "Cancel");
        shell.routePadButton("standard", "right");
        shell.routePadButton("standard", "south");
        tryCompare(shell, "visible", false);
        compare(services.backend.requests, 0);
    }
    function test_controller_quit_host() {
        shell.browse("192.0.2.63");
        services.backend.snapshot("PC", [game("42", "Game", true)], "42");
        services.backend.done(true);
        function openQuit() {
            tryCompare(control("allGamesShelf"), "activeFocus", true);
            waitForPolish(control("footerOptions").parent);
            click(control("footerOptions"));
            const details=control("gameDetails");tryCompare(details,"opened",true);
            keyClick(shell.routePadButton("standard", "down"));
            tryCompare(shell.activeFocusItem,"text","Quit host game…");
            keyClick(shell.routePadButton("standard", "south"));
            tryCompare(control("quitHostSession"),"opened",true);
            tryCompare(shell.activeFocusItem,"text","Cancel");
        }
        openQuit();shell.routePadButton("standard", "east");
        tryCompare(shell,"modalOpen",false);compare(services.backend.requests,1);
        openQuit();shell.routePadButton("standard", "down");shell.routePadButton("standard", "south");
        compare(services.backend.command,"ui-quit-session-v1");compare(services.backend.lastArgs,["42"]);
    }
    function test_pc_selection_dialog_and_footer() {
        const list = control("pcList"), title = control("pcHeroTitle");
        const confirm = control("footerConfirm"), options = control("footerOptions");
        tryCompare(list.footerItem, "activeFocus", true);
        compare(title.text, "Add a PC");
        compare(confirm.text, "Add PC");
        compare(options.visible, false);

        click(confirm);
        const addDialog = control("addPcDialog");
        tryCompare(addDialog, "opened", true);
        keyClick(Qt.Key_Escape);
        tryCompare(list.footerItem, "activeFocus", true);

        const paired = "192.0.2.60", candidate = "192.0.2.61";
        services.discovery.candidate(paired, "Living room");
        services.discovery.candidate(candidate, "Studio");
        services.backend.availability(paired, "paired", services.backend.libraryIdentity());
        services.backend.availability(candidate, "candidate", "");
        // First discovery selects the first available host, not Add PC.
        tryVerify(() => list.itemAtIndex(0) && list.itemAtIndex(0).activeFocus);
        keyClick(Qt.Key_Right);
        const studio = list.itemAtIndex(1);
        tryCompare(studio, "activeFocus", true);
        compare(title.text, "Studio");
        compare(confirm.text, "Pair");
        compare(options.text, "Options");
        click(options);
        tryCompare(control("pcActions"), "opened", true);
        compare(shell.endpoint, candidate);
        compare(confirm.visible, false);
        keyClick(Qt.Key_PageDown); // No navigation behind a popup.
        compare(shell.route, "pcs");
        keyClick(Qt.Key_Escape);
        tryCompare(studio, "activeFocus", true);
        keyClick(Qt.Key_Return);
        tryCompare(control("pairing"), "opened", true);
        compare(services.backend.requests, 1);
        compare(services.backend.command, "pair");
        compare(services.backend.lastEndpoint, candidate);
        compare(services.backend.lastArgs.length, 0);
        services.backend.pairingPin("0037");
        compare(control("pairing").pin, "0037");
        tryCompare(control("cancelPairing"), "activeFocus", true);
        keyClick(Qt.Key_Return);
        compare(services.backend.pairCancellations, 1);
        tryCompare(shell, "modalOpen", false);
        compare(control("pairing").pin, "");
        tryCompare(studio, "activeFocus", true);

        keyClick(Qt.Key_Left);
        tryCompare(title, "text", "Living room");
        compare(confirm.text, "Open");
        waitForPolish(confirm.parent); // The footer was hidden while pairing.
        click(confirm);
        compare(services.backend.command, "ui-library-v3");
        compare(services.backend.lastEndpoint, paired);
        compare(services.backend.requests, 2);
        services.backend.snapshot("Living room", [], "");
        services.backend.done(true);
        tryCompare(control("emptyLibraryChoosePc"), "activeFocus", true);
        compare(confirm.text, "Choose PC");
        compare(options.visible, false);
        click(confirm);
        tryCompare(list.itemAtIndex(0), "activeFocus", true);
    }
    Component { id: inputSettingsFixture; InputSettings {} }
    function test_player_one_default_and_saved_opt_out() {
        const input = createTemporaryObject(inputSettingsFixture, this);
        verify(input !== null);
        input.restore({});
        compare(input.forcePad, true);
        compare(input.pad.split(",")[1], "1");
        input.restore({forcePad: false});
        compare(input.forcePad, false);
        compare(input.pad.split(",")[1], "0");
        compare(input.snapshot().forcePad, false);
    }
    function test_desktop_settings_search_and_return() {
        keyClick(Qt.Key_PageDown);
        tryCompare(shell, "route", "settings");
        const filter = control("settingsFilter"), done = control("desktopSettingsDone");
        const rail = control("settingsCategoryList"), channels = control("audioChannels");
        tryCompare(rail.currentItem, "activeFocus", true);
        compare(filter.visible, true);
        compare(control("helpPanel").visible, false);
        compare(control("footerConfirm").visible, false);
        compare(channels.visible, false); // The search must reach outside the selected section.

        keyClick(Qt.Key_F, Qt.ControlModifier);
        tryCompare(filter, "activeFocus", true);
        for (const letter of "speaker layout") keyClick(letter);
        compare(filter.text, "speaker layout");
        keyClick(Qt.Key_Return); // Pick the result matched by its help text.
        tryCompare(channels, "activeFocus", true);
        compare(filter.text, "");
        compare(rail.currentItem.text, "Audio");
        keyClick(Qt.Key_Return);
        tryCompare(channels.popup, "opened", true);
        keyClick(Qt.Key_Down);
        keyClick(Qt.Key_Return);
        tryCompare(channels.popup, "visible", false);
        tryCompare(channels, "activeFocus", true);
        compare(channels.currentText, "5.1 surround");

        click(done);
        tryCompare(control("pcList").footerItem, "activeFocus", true);
    }
    function test_desktop_settings_help_and_backtab() {
        keyClick(Qt.Key_PageDown);
        const rail = control("settingsCategoryList"), filter = control("settingsFilter");
        tryCompare(rail.currentItem, "activeFocus", true);
        keyClick(Qt.Key_F, Qt.ControlModifier);
        tryCompare(filter, "activeFocus", true);
        for (const letter of "no matches") keyClick(letter);
        keyClick(Qt.Key_Escape);
        tryCompare(filter, "text", "");
        tryCompare(rail.currentItem, "activeFocus", true);

        // Resolution and its help link are reachable before choosing a PC.
        keyClick(Qt.Key_Tab);
        const size = shell.activeFocusItem;
        compare(size.settingsRowHost.settingsLabel, "Resolution");
        const more = size.settingsRowHost.desktopHelpLink;
        verify(more && more.visible);
        keyClick(Qt.Key_Tab);
        tryCompare(more, "activeFocus", true);
        keyClick(Qt.Key_Return);
        tryCompare(shell, "modalOpen", true);
        keyClick(Qt.Key_Escape);
        tryCompare(shell, "modalOpen", false);
        tryCompare(more, "activeFocus", true);
        keyClick(Qt.Key_Tab, Qt.ShiftModifier);
        tryCompare(size, "activeFocus", true);
        keyClick(Qt.Key_Backtab);
        tryCompare(rail.currentItem, "activeFocus", true);
        keyClick(Qt.Key_Tab);
        keyClick(Qt.Key_Tab);
        keyClick(Qt.Key_Tab);
        tryCompare(shell.settingGroups()[0][1], "activeFocus", true);
        keyClick(Qt.Key_Tab, Qt.ShiftModifier);
        tryCompare(more, "activeFocus", true);
        compare(shell.route, "settings");
    }
    function test_layout_data() {
        return [{tag: "desktop-minimum", w: 640, h: 480},
                {tag: "desktop-hd", w: 1280, h: 720}];
    }
    function test_layout(data) {
        shell.width = data.w;
        shell.height = data.h;
        const pc = control("pcList"), title = control("pcHeroTitle");
        const footer = control("footerConfirm"), root = shell.contentItem;
        // Compare painted positions, not nominal values from ConsoleStyle.
        function origin(item) { return item.mapToItem(root, 0, 0); }
        tryVerify(() => pc.width === data.w && pc.footerItem !== null);
        const card = pc.footerItem, instructions = control("pcInstructions"), scan = control("findPcs");
        waitForPolish(root);
        verify(card.width > card.height && card.height > 0, "Add PC is a visible landscape button");
        verify(origin(title).y + title.height <= origin(instructions).y, "Title clears setup instructions");
        verify(origin(instructions).y + instructions.height <= origin(card).y, "Setup instructions clear Add PC");
        verify(origin(card).x + card.width <= origin(scan).x && origin(scan).x + scan.width <= root.width);
        verify(origin(scan).y + scan.height <= origin(footer).y, "The empty state clears the footer");

        services.discovery.candidate("192.0.2.36", "Office");
        services.backend.availability("192.0.2.36", "candidate", "");
        tryVerify(() => pc.currentItem && pc.currentItem.activeFocus);
        waitForPolish(root);
        const primary = control("pcPrimary"), options = control("pcOptionsButton");
        verify(primary.visible && options.visible);
        // The root can be settled while the newly visible action row and
        // its containing column still have their empty-state positions.
        waitForPolish(title.parent);
        waitForPolish(primary.parent);
        verify(origin(title).y + title.height <= origin(primary).y);
        verify(origin(primary).x + primary.width <= origin(options).x);
        verify(origin(options).x + options.width <= root.width);
        verify(origin(scan).y + scan.height <= origin(pc).y, "Discovery clears the PC list");
        verify(origin(pc).y + pc.height <= origin(title).y, "Cards clear the host title");
        verify(origin(primary).y + primary.height <= origin(footer).y, "PC actions clear the footer");

        keyClick(Qt.Key_PageDown);
        const filter = control("settingsFilter"), done = control("desktopSettingsDone");
        const rail = control("settingsCategoryList"), rows = control("settingsContentFlick");
        tryCompare(rail.currentItem, "activeFocus", true);
        tryVerify(() => origin(filter).x + filter.width <= origin(done).x, 1000, "Search and Done do not overlap");
        verify(origin(done).x + done.width <= root.width, "Done is inside the toolbar");
        verify(origin(filter).y + filter.height <= origin(rail).y, "Toolbar clears sections");
        verify(origin(rail).x + rail.width <= origin(rows).x && rows.width > 0, "Settings panes are side by side");
        verify(origin(rows).y + rows.height <= root.height, "Settings content fits the window");
    }
    function test_cover_revisions_survive_refresh_only_while_matching() {
        const snapshot = (revision, fields, running = false) => {
            const row = game("42", "Same game", running);
            if (revision) row.artworkRevision = revision;
            if (fields) row.fields = fields;
            services.backend.snapshot("Studio", [row], "42");
            services.backend.done(true);
            compare(services.artwork.revisions, [revision || ""]);
            compare(shell.catalog[0].appid, "42");
            compare(shell.catalog[0].fields, fields);
        };
        shell.browse("192.0.2.63");
        const initial = {Source: ["one", "two"], appid: ["7"]};
        snapshot("first", initial);
        const shelf = control("allGamesShelf");
        compare(shelf.currentApp().fields.Source, ["one", "two"]);
        compare(shelf.currentApp().fields.appid, ["7"]);
        compare(shelf.currentApp().artworkRevision, "first");
        const cover = Qt.resolvedUrl("covers/orbit-relay.svg").toString();
        services.artwork.ready("42", cover);
        shell.refreshLibrary();
        snapshot("first", initial);
        compare(shell.catalog[0].boxart, cover);
        compare(services.artwork.queued, ["42"]);
        shell.refreshLibrary();
        snapshot("second", {Source: ["new"]}, true);
        compare(control("selectedGameContext").text, "Running on Studio");
        compare(shell.catalog[0].boxart, "");
        compare(services.artwork.queued, ["42", "42"]);
        compare(shelf.currentApp().fields.Source, ["new"]);
        compare(shelf.currentApp().fields.appid, undefined);
        compare(shelf.currentApp().artworkRevision, "second");
        shell.refreshLibrary();
        snapshot();
        compare(control("selectedGameContext").text, "Studio");
        verify(!shelf.currentApp().artworkRevision);
        verify(!shelf.currentApp().fields || !Object.keys(shelf.currentApp().fields).length);
        shell.refreshLibrary();
        snapshot("third", {Source: ["restored"]});
        compare(shelf.currentApp().fields.Source, ["restored"]);
        compare(shelf.currentApp().artworkRevision, "third");
    }
    function test_disconnect_refreshes_resume_quit_and_cached_artwork_data() {
        return [{tag: "windowed", fullscreen: false}, {tag: "fullscreen", fullscreen: true}];
    }
    function test_disconnect_refreshes_resume_quit_and_cached_artwork(data) {
        const backend = services.backend;
        const games = running => [game("42", "Kept game", running), game("7", "Other game", false)];
        const cover = Qt.resolvedUrl("covers/orbit-relay.svg").toString();
        services.artwork.hits = {"42": cover};
        shell.browse("192.0.2.63");
        backend.snapshot("Studio", games(false), "42");
        backend.done(true);
        if (data.fullscreen) {
            // Use the launcher's explicit mode so its deferred startup
            // policy also restores fullscreen after the stream ends.
            shell.toggleFullscreen();
            tryCompare(shell, "visibility", Window.FullScreen);
        }
        const all = control("allGamesShelf"), quit = control("footerQuitHost");
        tryCompare(all, "activeFocus", true);
        compare(all.currentApp().boxart, cover);
        compare(services.artwork.queued, ["7"]);
        compare(quit.visible, false);
        verify(shell.play("42"));
        tryCompare(control("gameActionSegue"), "opened", true);
        verify(findChild(shell, "stopLaunch") === null);
        backend.streamConnected();
        backend.recentlyPlayed = ["42"];
        backend.done(true);
        compare(backend.command, "refresh-library");
        compare(all.currentApp().boxart, cover);

        // A direct-launch preference must never launch anything on a refresh.
        backend.directId = "7";
        backend.snapshot("Studio", games(true), "42");
        backend.done(true);
        tryCompare(control("selectedGameContext"), "text", "Running on Studio");
        compare(control("footerConfirm").text, "Resume");
        compare(control("recentShelf").currentApp().running, true);
        compare(all.currentApp().boxart, cover);
        verify(quit.visible);
        keyClick(Qt.Key_Right);
        compare(all.currentApp().appid, "7");
        keyClick(Qt.Key_Delete);
        const prompt = control("quitHostSession");
        tryCompare(prompt, "opened", true);
        compare(prompt.appId, "42");
        verify(prompt.message.includes("Kept game"));
        compare(backend.requests, 3); // Disconnect refreshed; it did not quit.
        keyClick(Qt.Key_Escape);
        tryCompare(prompt, "visible", false);
        waitForPolish(quit.parent);
        click(quit);
        tryCompare(prompt, "opened", true);
        prompt.accept();
        compare(backend.command, "ui-quit-session-v1");
        compare(backend.lastArgs, ["42"]);
        const progress = control("gameActionSegue");
        tryCompare(progress, "opened", true);
        // The loader can still own the hidden launch page until deferred
        // deletion. Check all three controls on the visible quit page.
        const view = control("gameActionView");
        const layoutName = data.fullscreen ? "fullscreenLaunchView" : "compactLaunchView";
        tryVerify(() => findChild(view, layoutName)?.visible === true);
        const layout = findChild(view, layoutName);
        const image = findChild(layout, data.fullscreen ? "launchArtwork" : "compactGameArtwork");
        tryCompare(image, "status", Image.Ready);
        compare(image.source.toString(), cover);
        compare(findChild(layout, data.fullscreen ? "launchStatus" : "compactGameStatus").text, "Quitting Kept game…");
        tryCompare(findChild(layout, data.fullscreen ? "launchProgress" : "compactGameProgress"), "running", true);
        keyClick(Qt.Key_Escape);
        verify(progress.opened);
        backend.message("Host confirmed quit.");
        backend.done(true);
        compare(backend.command, "refresh-library");
        backend.snapshot("Studio", games(false), "42");
        backend.done(true);
        compare(shell.task, "");
        tryCompare(progress, "visible", false);
        compare(all.currentApp().appid, "7"); // Preserve the current selection.
        compare(control("recentShelf").currentApp().running, false);
        tryCompare(quit, "visible", false);
        compare(backend.requests, 5);
    }
    function test_hosted_multiseat_details_data() {
        return [
            {tag: "launch", running: false, text: "Launch in isolated session"},
            {tag: "resume", running: true, text: "Resume isolated session"}
        ];
    }
    function test_hosted_multiseat_details(data) {
        const backend = services.backend;
        shell.cliRequest = {serviceEndpoint: "127.0.0.1:48089"};
        backend.seatState = {state: "local", port: 0, always: false};
        shell.browse(shell.cliRequest.serviceEndpoint);
        backend.snapshot("Studio", [game("42", "Orbit", data.running)], "42");
        backend.done(true);
        tryCompare(control("allGamesShelf"), "activeFocus", true);
        waitForPolish(control("footerOptions").parent);
        if (data.running) keyClick(Qt.Key_Menu);
        else click(control("footerOptions"));
        const dialog = control("gameDetails");
        tryCompare(dialog, "opened", true);
        const isolated = control("gameIsolated");
        verify(isolated.visible && isolated.enabled);
        compare(isolated.text, data.text);
        tryCompare(isolated, "activeFocus", true);
        verify(!findChild(dialog.contentItem, "gameConsole"));
        verify(!findChild(dialog.contentItem, "gamePlayButton"));
        waitForPolish(isolated.parent);
        if (data.running) keyClick(Qt.Key_Return);
        else click(isolated);
        tryCompare(backend, "command", "stream");
        compare(backend.lastArgs[0], "42");
        compare(backend.lastArgs.filter(arg => arg.startsWith("--seat=")), ["--seat=isolated"]);
        verify(!backend.lastArgs.includes("--launch") && !backend.lastArgs.includes("--resume"));
        compare(backend.seatState.always, false);
        backend.done(false);
    }
    function test_launch_context_is_per_client_and_preserves_preferences() {
        const endpoint = "127.0.0.1:48089";
        const backend = services.backend;
        backend.seatState = {state: "local", port: 0, always: true};
        shell.browse(endpoint);
        backend.snapshot("Studio", [game("42", "Orbit", false)], "42");
        backend.done(true);
        verify(Object.isFrozen(shell.launchContext));
        verify(!shell.launchContext.hosted);
        verify(shell.launchModel.actions.some(a => a.choice === "console" && a.available));
        verify(shell.launchModel.preference.checked);
        shell.cliRequest = {serviceEndpoint: endpoint};
        verify(shell.launchContext.hosted);
        verify(!shell.launchModel.actions.some(a => a.choice === "console"));
        verify(!shell.launchModel.preference.visible);
        verify(!!shell.launchModel.prepare("console").error);
        compare(shell.launchModel.prepare("").replace, "--seat=isolated");
        const snapshot = shell.launchSnapshot;
        shell.launchSnapshot = shell.launchModel.withdrawn;
        verify(!!shell.launchModel.prepare("").error);
        verify(shell.launchModel.suppressAutomatic);
        shell.launchSnapshot = snapshot;
        shell.cliRequest = {};
        verify(!shell.launchContext.hosted);
        compare(shell.launchModel.prepare("console").append, "--seat=console");
        verify(shell.launchModel.preference.checked);
    }
    function test_hosted_multiseat_unavailable() {
        const backend = services.backend;
        shell.cliRequest = {serviceEndpoint: "127.0.0.1:48089"};
        for (const state of ["disabled", "console-only", "ready"]) {
            backend.seatState = {state, port: state === "ready" ? 48189 : 0};
            shell.browse(shell.cliRequest.serviceEndpoint);
            backend.snapshot("Studio", [game("42", "Orbit", false)], "42");
            backend.done(true);
            verify(!shell.play("42", "isolated"));
            verify(shell.note.length > 0);
            compare(backend.command, "ui-library-v3");
            verify(!shell.launchModel.actions.some(a => a.available && a.choice));
        }
    }
    function test_multiseat_launch_data() {
        return [
            {tag: "local-isolated", local: true, action: "gameIsolated", always: false, expected: "--seat=isolated"},
            {tag: "local-default", local: true, action: "gamePlayButton", always: true, expected: "--seat=isolated"},
            {tag: "local-console", local: true, action: "gameConsole", always: true, expected: "--seat=console"},
            {tag: "ordinary-resume", action: "gamePlayButton", always: false, expected: "--resume"},
            {tag: "managed-resume", local: true, action: "gamePlayButton", always: false, expected: "--resume"},
            {tag: "console-only-launch", state: "console-only", action: "gamePlayButton", always: false, expected: "--launch"},
            {tag: "disabled-resume", state: "disabled", action: "gamePlayButton", always: false, expected: "--resume"},
            {tag: "isolated-override", action: "gameIsolated", always: false, expected: "--seat=isolated:48189"},
            {tag: "isolated-default", action: "gamePlayButton", always: true, expected: "--seat=isolated:48189"},
            {tag: "console-override", action: "gameConsole", always: true, expected: "--seat=console"}
        ];
    }
    function test_retained_worker_default_actions() {
        const backend = services.backend;
        const generation = "1234567890abcdef1234567890abcdef";
        backend.seatState = {state: "local", port: 0, isolatedGame: "42", generation, always: false};
        shell.browse("192.0.2.63");
        backend.snapshot("Studio", [game("42", "Orbit", false), game("43", "Other", false)], "0");
        backend.done(true);
        tryCompare(control("footerConfirm"), "text", "Resume");
        compare(control("selectedGameContext").text, "Running on Studio");
        verify(control("allGamesShelf").currentApp().running);
        verify(!shell.catalog[0].running); // Not a console resume.
        compare(control("footerQuitHost").text, "Quit host game…");
        verify(control("footerQuitHost").visible);
        compare(shell.actionsFor("43").primary, "");
        verify(!shell.launchModel.prepare("", "43").replace);
        compare(shell.launchModel.prepare("console", "42").append, "--seat=console");
        keyClick(Qt.Key_Delete);
        const prompt = control("quitHostSession");
        tryCompare(prompt, "opened", true);
        compare(prompt.appId, "42");
        compare(prompt.action.generation, generation);
        keyClick(Qt.Key_Escape);
        tryCompare(prompt, "visible", false);
        verify(shell.play("42"));
        verify(backend.lastArgs.includes("--seat=isolated"));
        verify(!backend.lastArgs.includes("--launch"));
        backend.done(false);
    }
    function test_one_quit_for_running_title_data() {
        return [{tag: "isolated-only", same: false}, {tag: "both", same: true}];
    }
    function test_one_quit_for_running_title(data) {
        const backend = services.backend;
        const generation = "1234567890abcdef1234567890abcdef";
        backend.seatState = {state: "local", port: 0, isolatedGame: "42", generation};
        backend.recentlyPlayed = ["42"];
        shell.browse("192.0.2.63");
        const games = [game("42", "Orbit", data.same), game("43", "Other", false)];
        backend.snapshot("Studio", games, "42");
        backend.done(true);
        verify(control("recentShelf").currentApp().running);
        const details = control("gameDetails");
        shell.showDetails("43");
        tryCompare(details, "opened", true);
        verify(!control("gameQuitHostButton").visible);
        details.close();
        tryCompare(details, "visible", false);
        shell.showDetails("42");
        tryCompare(details, "opened", true);
        compare(control("gameConsole").text, data.same ? "Resume console session" : "Launch in console session");
        verify(!findChild(details.contentItem, "gameQuitIsolatedButton"));
        const quit = control("gameQuitHostButton");
        verify(quit.visible);
        compare(quit.text, "Quit host game…");
        quit.clicked();
        const prompt = control("quitHostSession");
        tryCompare(prompt, "opened", true);
        compare(prompt.title, "Quit host game?");
        verify(prompt.message.includes("Orbit"));
        tryVerify(() => shell.activeFocusItem?.text === "Cancel");
        shell.routePadButton("standard", "down");
        tryVerify(() => shell.activeFocusItem?.text === "Quit host game");
        shell.routePadButton("standard", "south");
        compare(backend.command, "ui-quit-session-v1");
        compare(backend.lastArgs, ["42", "core.multiseat", generation]);
        backend.done(true);
        compare(backend.command, "refresh-library");
        backend.seatState = {state: "local", port: 0};
        backend.snapshot("Studio", games, "42");
        backend.done(true);
        compare(control("recentShelf").currentApp().running, data.same);
        compare(control("selectedGameContext").text, data.same ? "Running on Studio" : "Studio");
        compare(control("footerQuitHost").visible, data.same);
        if (data.same) {
            keyClick(Qt.Key_Delete);
            tryCompare(prompt, "opened", true);
            prompt.accept();
            compare(backend.lastArgs, ["42"]);
        }
    }
    function test_distinct_running_titles_and_activity_withdrawal() {
        const backend = services.backend;
        const generation = "1234567890abcdef1234567890abcdef";
        backend.seatState = {state: "local", port: 0, isolatedGame: "42", generation};
        shell.browse("192.0.2.63");
        backend.snapshot("Studio", [game("42", "Orbit", false), game("43", "Other", true)], "43");
        backend.done(true);
        compare(shell.quitAppId, "43");
        shell.showDetails("42"); // The focused shelf is still on the other title.
        tryCompare(control("gameDetails"), "opened", true);
        verify(control("gameQuitHostButton").visible);
        control("gameQuitHostButton").clicked();
        const prompt = control("quitHostSession");
        tryCompare(prompt, "opened", true);
        compare(prompt.appId, "42");
        compare(prompt.action.generation, generation);
        prompt.reject();
        tryCompare(prompt, "visible", false);
        tryCompare(control("allGamesShelf"), "activeFocus", true);
        keyClick(Qt.Key_Left);
        tryCompare(shell, "quitAppId", "42");
        shell.refreshLibrary();
        backend.done(false);
        compare(control("selectedGameContext").text, "Studio");
        compare(control("footerConfirm").text, "Play");
        compare(shell.quitAppId, "43");
    }
    function test_quit_command_uses_provider_activity() {
        const backend = services.backend;
        const generation = "1234567890abcdef1234567890abcdef";
        backend.seatState = {state: "local", port: 0, isolatedGame: "42", generation};
        shell.cliRequest = {command: "quit", endpoint: "192.0.2.63"};
        control("cliEntry").begin({});
        backend.snapshot("Studio", [game("42", "Orbit", false)], "42");
        backend.done(true);
        const prompt = control("quitHostSession");
        tryCompare(prompt, "opened", true);
        compare(prompt.title, "Quit host game?");
        prompt.accept();
        compare(backend.lastArgs, ["42", "core.multiseat", generation]);
    }
    function test_disabled_provider_does_not_keep_a_running_badge() {
        const backend = services.backend;
        backend.seatState = {state: "local", port: 0, isolatedGame: "42", generation: "0123456789abcdef0123456789abcdef", always: true};
        shell.browse("192.0.2.63");
        const games = [game("42", "Orbit", false)];
        backend.snapshot("Studio", games, "42");
        backend.done(true);
        compare(control("footerConfirm").text, "Resume");
        compare(control("selectedGameContext").text, "Running on Studio");
        shell.refreshLibrary();
        backend.seatState = Object.assign({}, backend.seatState, {state: "disabled", always: false});
        backend.snapshot("Studio", games, "42");
        backend.done(true);
        compare(control("selectedGameContext").text, "Studio");
        compare(control("footerConfirm").text, "Play");
        verify(!control("footerQuitHost").visible);
    }
    function test_explicit_console_ignores_provider_badge() {
        const backend = services.backend;
        backend.seatState = {state: "local", port: 0, isolatedGame: "42", generation: "0123456789abcdef0123456789abcdef"};
        shell.browse("192.0.2.63");
        backend.snapshot("Studio", [game("42", "Orbit", false)], "42");
        backend.done(true);
        verify(shell.play("42", "console"));
        compare(backend.lastArgs.slice(0, 2), ["42", "--launch"]);
        verify(backend.lastArgs.includes("--seat=console"));
        backend.done(false);
    }
    function test_multiseat_launch(data) {
        const backend = services.backend;
        const state = data.state || (data.local ? "local" : "ready");
        backend.seatState = {state, port: state === "ready" ? 48189 : 0, always: data.always};
        shell.browse("192.0.2.63");
        const running = data.expected !== "--launch";
        backend.snapshot("Studio", [game("42", "Orbit", running)], running ? "42" : "0");
        backend.done(true);
        shell.showDetails("42");
        tryCompare(control("gameDetails"), "opened", true);
        const button = control(data.action);
        verify(button.visible && button.enabled);
        button.clicked();
        compare(backend.command, "stream");
        compare(backend.lastArgs[0], "42");
        const flags = backend.lastArgs.filter(arg => arg === "--resume" || arg === "--launch" || arg.startsWith("--seat="));
        compare(flags, data.expected === "--seat=console" ? ["--resume", data.expected] : [data.expected]);
        compare(backend.seatState.always, data.always);
        backend.done(false);
    }
    function test_multiseat_console_only_blocks_default_and_keeps_explicit_console() {
        const backend = services.backend;
        backend.seatState = {state: "console-only", port: 0, always: true};
        shell.browse("192.0.2.63");
        backend.snapshot("Studio", [game("42", "Orbit", false)], "42");
        backend.done(true);
        verify(!shell.play("42"));
        compare(backend.command, "ui-library-v3");
        shell.showDetails("42");
        tryCompare(control("gameDetails"), "opened", true);
        verify(!control("gameIsolated").visible);
        verify(control("gameConsole").visible);
        control("gameConsole").clicked();
        compare(backend.command, "stream");
        verify(backend.lastArgs.includes("--seat=console"));
        backend.done(false);
    }
    function test_multiseat_preference_and_withdrawal() {
        const backend = services.backend;
        backend.seatState = {state: "ready", port: 48189, always: false};
        shell.browse("192.0.2.63");
        backend.snapshot("Studio", [game("42", "Orbit", false)], "42");
        backend.done(true);
        shell.category = 3;
        shell.navigate("settings");
        const toggle = control("alwaysIsolated");
        tryCompare(toggle, "visible", true);
        for (const value of [true, false, true]) {
            toggle.click();
            compare(backend.seatState.always, value);
        }
        shell.navigate("library");
        backend.seatState = {state: "disabled", always: true};
        shell.browse("192.0.2.63");
        backend.snapshot("Studio", [game("42", "Orbit", false)], "42");
        backend.done(true);
        verify(!shell.play("42"));
        compare(backend.command, "ui-library-v3");
        shell.showDetails("42");
        tryCompare(control("gameDetails"), "opened", true);
        verify(control("configureMultiseat").visible);
        verify(!control("gameConsole").visible && !control("gameIsolated").visible);
    }
    function test_resume_without_paired_session_extension() {
        const backend = services.backend;
        shell.browse("192.0.2.63");
        backend.snapshot("Studio", [game("42", "Retained game", true)], "42");
        backend.done(true);
        tryCompare(control("footerConfirm"), "text", "Resume");
        waitForPolish(control("footerOptions").parent);
        click(control("footerOptions"));
        tryCompare(control("gameDetails"), "opened", true);
        tryCompare(control("gamePlayButton"), "text", "Resume");
        compare(control("gameQuitHostButton").visible, true);
        control("gamePlayButton").clicked();
        compare(backend.command, "stream");
        compare(backend.lastArgs.slice(0, 2), ["42", "--resume"]);
        backend.done(false);
    }
    function test_library_shelves_details_and_footer() {
        const backend = services.backend;
        backend.recentlyPlayed = ["3"];
        shell.browse("192.0.2.63");
        backend.snapshot("Studio", [game("1", "Drift", false), game("2", "Orbit", false),
                                    game("3", "Night Shift", true)], "3");
        backend.done(true);
        const all = control("allGamesShelf"), recent = control("recentShelf");
        const title = control("selectedGameTitle"), context = control("selectedGameContext");
        const confirm = control("footerConfirm"), options = control("footerOptions");
        const rows = control("footerRows");
        tryCompare(recent, "activeFocus", true);
        compare(title.text, "Night Shift");
        compare(context.text, "Running on Studio");
        compare(confirm.text, "Resume");
        compare(rows.visible, true);
        compare(rows.enabled, false);

        keyClick(Qt.Key_Down);
        tryCompare(all, "activeFocus", true);
        keyClick(Qt.Key_Left);
        compare(title.text, "Orbit");
        compare(context.text, "Studio");
        compare(confirm.text, "Play");
        compare(options.text, "Details");
        click(options);
        const details = control("gameDetails");
        tryCompare(details, "opened", true);
        compare(details.game.appid, "2");
        compare(confirm.visible, false);
        keyClick(Qt.Key_Escape);
        tryCompare(all, "activeFocus", true);
        compare(title.text, "Orbit");

        keyClick(Qt.Key_PageDown);
        tryCompare(shell, "route", "settings");
        keyClick(Qt.Key_Escape);
        tryCompare(all, "activeFocus", true);
        compare(title.text, "Orbit");
        keyClick(Qt.Key_Up);
        tryCompare(recent, "activeFocus", true);
        compare(title.text, "Night Shift");
        keyClick(Qt.Key_Down);
        tryCompare(all, "activeFocus", true);
        click(confirm);
        compare(backend.command, "stream");
        compare(backend.lastArgs.slice(0, 2), ["2", "--launch"]);
        compare(backend.requests, 2);
        backend.done(false);
    }
}
