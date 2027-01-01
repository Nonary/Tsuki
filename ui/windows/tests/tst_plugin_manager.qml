import QtQuick
import QtTest
import QtQuick.Controls as Controls
import ".."

// UI integration tests. The mock only models LauncherPlugins' asynchronous
// wire boundary. Snapshots are replies, never the result of clicking a control.
TestCase {
    name: "PluginManager"
    when: windowShown

    Component {
        id: fixture
        LauncherMocks {
            property alias window: app
            Main { id: app; launcherPreferences: prefs; launcherUpdates: releaseCheck }
        }
    }
    property var services
    readonly property var app: services ? services.window : null
    readonly property var manager: services ? services.backend.plugins : null
    readonly property string official: "streaming:collection"
    readonly property string lutId: "test.soft-light"
    readonly property string lutContract: "post-process/luma-lut/1"
    function repo(address) {
        return {address, name: address === official ? "Tsuki Collection" : "Test Studio",
                description: "Color and light", official: address === official, status: "ready",
                fingerprint: "35".repeat(32)};
    }
    function row(extra) {
        return Object.assign({id: lutId, name: "Soft Light", description: "Soften highlights",
            details: "A host-applied luminance curve.", repo: official, version: "1.0.0", sha256: "ef".repeat(32),
            publisher: "Test Studio", category: "Video", icon: "tune", contract: lutContract, conflictingPreference: "grayscale",
            platforms: [], dependencies: {}, optionalDependencies: {}, min_version: "", enabled: false, revision: "ab".repeat(32),
            compatible: true, configurable: true, reason: "", status: "available", updateAvailable: false, config: {strength: 65},
            settings: [{key: "strength", label: "Strength", help: "Intensity", kind: "integer",
                        default: 65, min: 0, max: 100, choices: []}]}, extra || {});
    }
    function snapshot(installed, available, repositories) {
        return {installed: installed || [], available: available || [],
                repositories: repositories || [repo(official)], providers: []};
    }
    function init() {
        LauncherNavigation.inputMethod = "keyboard";
        services = createTemporaryObject(fixture, this);
        verify(services !== null);
        app.requestActivate();
        tryCompare(app, "active", true);
    }
    // Qt's object-parent search omits some Repeater delegates. Their hit
    // targets are visual children, including popups reparented to the overlay.
    function lookup(name) {
        function visit(parent) {
            for (const child of parent.children) {
                if (child.objectName === name) return child;
                const nested = visit(child);
                if (nested) return nested;
            }
            return null;
        }
        return findChild(app, name) || visit(app.contentItem);
    }
    function item(name) {
        tryVerify(() => !!lookup(name), 1500, "Missing: " + name);
        return lookup(name);
    }
    function focused(name) {
        tryVerify(() => app.activeFocusItem && app.activeFocusItem.objectName === name, 1500,
                  "Expected focus on " + name);
    }
    function pad(button) {
        const pulse = app.routePadButton("standard", button);
        if (pulse) keyClick(pulse);
    }
    function openBrowser(state, width, height) {
        app.width = width || 1280; app.height = height || 720;
        app.gamepadConnected = true;
        manager.initial = state;
        pad("r");
        tryCompare(app, "route", "settings");
        const rail = item("settingsCategoryList");
        tryCompare(rail.currentItem, "activeFocus", true);
        const idx = app.categories.indexOf("Plugins");
        verify(idx >= 0);
        for (let i = 0; i < idx; i++) pad("down");
        compare(app.category, idx);
        pad("right");
        tryCompare(manager, "loaded", true);
        tryCompare(item("pluginSettings"), "visible", true);
        compare(manager.calls.length, 1);
        compare(manager.calls[0].action, "state");
        compare(services.backend.requests, 0);
        const browser = item("pluginBrowser");
        tryCompare(browser, "opened", true);
        focused("pluginBrowserControls");
        return browser;
    }
    // The compact view remains available for dense inventories and local
    // permissions. Reach it through the same menu as a user.
    function openPlugins(state, width, height) {
        const browser = openBrowser(state, width, height);
        pad("north");
        const index = browser.commands.findIndex(command => command.key === "list");
        verify(index >= 0);
        for (let i = 0; i < index; ++i) pad("down");
        pad("south");
        tryCompare(browser, "visible", false);
        focused("pluginTabInstalled");
        return item("pluginSettings");
    }
    // Set focus on a named hit target to scroll long test data into view, then
    // use an actual mouse click. DPAD traversal scenarios do not use this helper.
    function click(name) {
        const obj = item(name);
        verify(obj.visible && obj.enabled, "Not selectable: " + name);
        waitForPolish(app);
        obj.forceActiveFocus();
        waitForPolish(app);
        mouseClick(obj, obj.width / 2, obj.height / 2);
    }
    function approveReview(expected) {
        const dialog = item("pluginReview");
        tryCompare(dialog, "opened", true);
        verify(dialog.contentItem.contentChildren[0].text.includes(expected));
        verify(!manager.busy);
        verify(dialog.contentItem.height > 0 && dialog.contentItem.width > 0);
        const ok = dialog.standardButton(Controls.Dialog.Ok);
        verify(ok.visible && ok.enabled);
        mouseClick(ok);
        tryCompare(manager, "busy", true);
    }
    function expectRequest(action, args) {
        tryCompare(manager, "action", action);
        compare(manager.busy, true);
        compare(manager.calls[manager.calls.length - 1].args, args);
    }
    function test_plugin_updates_are_on_by_default_and_can_be_disabled() {
        openPlugins(snapshot(), 800, 600);
        const toggle = item("automaticPluginUpdates");
        verify(toggle.checked);
        click("automaticPluginUpdates");
        tryCompare(services.prefs, "automaticPluginUpdates", false);
        click("pluginTabAvailable");
        verify(!toggle.visible);
        click("pluginTabInstalled");
        verify(toggle.visible && !toggle.checked);
        click("automaticPluginUpdates");
        tryCompare(services.prefs, "automaticPluginUpdates", true);
    }
    function test_local_filter_import_requires_a_selected_pair_and_starts_disabled() {
        manager.localFiltersAllowed = true;
        openPlugins(snapshot(), 800, 600);
        click("pluginTabAvailable");
        click("pluginLocal");
        verify(!item("pluginLocalInstall").visible);
        manager.localFiles = ["first", "levels"];
        click("pluginLocalScan");
        click("pluginLocalNext");
        click("pluginLocalInstall");
        approveReview("Unsigned");
        expectRequest("install-native", ["levels"]);
        manager.finish({ok:true, message:"Installed", state:snapshot([
            {id:"local.video-filter.levels", name:"Levels", packageStatus:"local", enabled:false}
        ])});
        verify(item("pluginViewInstalled").visible);
        compare(manager.calls.length, 2);
    }
    function test_local_filter_permissions_are_opt_in_and_scoped_to_the_local_pane() {
        manager.localFiltersAllowed = true;
        const pane = openPlugins(snapshot(), 800, 600);
        const admin = item("pluginGuestAdminToggle"), gpu = item("pluginGpu");
        verify(!admin.visible && !gpu.visible);
        pad("right"); focused("pluginTabAvailable"); pad("south");
        pad("down"); focused("pluginSearch");
        pad("right"); focused("pluginFilter");
        pad("right"); focused("pluginLocal");
        verify(!admin.visible && !gpu.visible);
        pad("south");
        pad("down"); focused("pluginLocalScan");
        pad("down"); focused("pluginGuestAdminToggle");
        verify(!admin.checked && gpu.currentIndex === 0 && gpu.currentText === "No GPU");
        pad("south");
        tryCompare(services.prefs, "pluginGuestAdmin", true);
        pad("down"); focused("pluginGpu");
        gpu.activated(2);
        compare(services.prefs.pluginGpu, "0000:01:00.0");
        compare(gpu.currentIndex, 2);
        compare(gpu.currentText, "NVIDIA · 0000:01:00.0");
        services.prefs.pluginGpu = "0000:02:00.0";
        tryCompare(gpu, "currentIndex", 3);
        verify(gpu.currentText.includes("Unavailable"));
        gpu.activated(0);
        compare(services.prefs.pluginGpu, "");
        pad("up"); focused("pluginGuestAdminToggle");
        pane.changeTab("core");
        verify(!admin.visible && !gpu.visible);
        verify(!pane.rows.includes(admin) && !pane.rows.includes(gpu));
    }
    function test_shader_sharing_requires_an_eligible_effect_review_and_device() {
        const windows = Qt.platform.os === "windows";
        if (!windows && Qt.platform.os !== "linux") skip("No isolated draw devices");
        const state = snapshot(), id = "core.video-draw.effect";
        state.providers = [{id:id, name:"Scale", contract:"video-draw/1", packaged:true,
                            drawGpuEligible:true, drawShaderResources:true},
                           {id:"core.video-draw.hud", name:"HUD", contract:"video-draw/1", packaged:true,
                            drawGpuEligible:true, drawShaderResources:false}];
        const pane = openPlugins(state, 800, 600);
        pane.changeTab("core");
        const action = item("chooseShaders_" + id);
        const forget = item("forgetShaders");
        verify(!lookup("chooseShaders_core.video-draw.hud"));
        verify(!action.visible && !forget.visible);
        item("drawGpu_" + id).activated(1);
        tryCompare(action, "visible", true);
        verify(pane.rows.includes(action));
        services.prefs.restrictedScene = true;
        tryCompare(action, "visible", false);
        services.prefs.restrictedScene = false;
        const file = "file:///packs/my%20library.dll";
        const review = item("shaderReview");
        review.preview("core.video-draw.other", file, "");
        tryCompare(review, "opened", true);
        verify(!review.token && !forget.visible);
        verify(!review.standardButton(Controls.Dialog.Ok));
        review.close();
        tryCompare(review, "visible", false);
        review.preview(id, file, "");
        tryCompare(review, "opened", true);
        verify(review.contentItem.height > 0 && review.contentItem.width > 0);
        verify(!forget.visible);
        review.reject();
        tryCompare(review, "visible", false);
        compare(services.prefs.reviewOwner, "");
        verify(!forget.visible);
        review.preview(id, file, windows ? "" : "file:///library.so.1");
        tryCompare(review, "opened", true);
        const confirm = review.standardButton(Controls.Dialog.Ok);
        verify(confirm && confirm.visible && confirm.enabled);
        const center = confirm.mapToItem(app.contentItem, confirm.width / 2, confirm.height / 2);
        verify(center.x > 0 && center.x < app.width && center.y > 0 && center.y < app.height);
        mouseClick(confirm);
        tryCompare(review, "visible", false);
        tryCompare(forget, "visible", true);
        compare(services.prefs.drawResourceOwner, id);
        verify(pane.rows.includes(forget));
        forget.clicked();
        tryCompare(forget, "visible", false);
        verify(action.visible);
        item("drawGpu_" + id).activated(0);
        tryCompare(action, "visible", false);
    }
    function test_draw_gpu_is_separate_from_local_filters() {
        const windows = Qt.platform.os === "windows";
        if (!windows && Qt.platform.os !== "linux") skip("No isolated draw devices");
        const state = snapshot();
        const panel = "core.video-draw.panel";
        const binary = "core.controller-source.pad";
        state.providers = [{id:panel, name:"Panel", contract:"video-draw/1", packaged:true,
                            drawGpuEligible:true, drawGpuLibrary:binary},
                           {id:"core.video-draw.demo", name:"Demo", contract:"video-draw/1", packaged:true, drawGpuEligible:true},
                           {id:"core.video-draw.overlay", name:"Overlay", contract:"video-draw/1", packaged:true, drawGpuEligible:true},
                           {id:"core.video-draw.plan", name:"Plan", contract:"video-draw/1", packaged:true, drawGpuEligible:false}];
        const pane = openPlugins(state);
        const gpu = item("drawGpu_core.video-draw.demo");
        const overlay = item("drawGpu_core.video-draw.overlay");
        verify(!lookup("drawGpu_core.video-draw.plan"));
        verify(!gpu.visible);
        pane.changeTab("core");
        tryCompare(gpu, "visible", true);
        compare(gpu.count, windows ? 2 : 3);
        compare(gpu.currentIndex, 0);
        gpu.activated(1);
        const first = "core.video-draw.demo=" + (windows ? "hardware" : "0000:00:02.0");
        const second = "core.video-draw.overlay=" + (windows ? "hardware" : "0000:01:00.0");
        compare(services.prefs.drawGpu, first);
        compare(overlay.currentIndex, 0);
        verify(pane.rows.includes(gpu) && pane.rows.includes(overlay));
        overlay.activated(windows ? 1 : 2);
        compare(services.prefs.drawGpu, first + "," + second);
        compare(gpu.currentIndex, 1);
        compare(services.prefs.pluginGpu, "");
        services.prefs.drawGpu += ",core.video-draw.old=" + (windows ? "hardware" : "0000:00:03.0");
        const clean = item("forgetMissingGpu");
        tryCompare(clean, "visible", true);
        clean.clicked();
        compare(services.prefs.drawGpu, first + "," + second);
        tryCompare(clean, "visible", false);
        services.prefs.activeCoreSandbox = false;
        tryCompare(gpu, "visible", false);
        services.prefs.activeCoreSandbox = true;
        gpu.activated(0);
        compare(services.prefs.drawGpu, second);
        compare(overlay.currentIndex, windows ? 1 : 2);
        overlay.activated(0);
        compare(services.prefs.drawGpu, "");
        const alias = item("drawGpu_" + panel);
        const device = windows ? "hardware" : "0000:00:02.0";
        services.prefs.drawGpu = panel + "=" + device;
        compare(alias.currentIndex, 0);
        tryCompare(clean, "visible", true);
        alias.activated(1);
        compare(services.prefs.drawGpu, panel + "@" + binary + "=" + device);
        tryCompare(clean, "visible", false);
        services.prefs.drawGpu = panel + "@core.controller-source.other=" + device;
        compare(alias.currentIndex, 0);
        tryCompare(clean, "visible", true);
        clean.clicked();
        compare(services.prefs.drawGpu, "");
    }
    function test_core_plugins_are_visible_but_not_managed_installations() {
        const state = snapshot();
        state.providers = [{id:"core.vrr", name:"Variable refresh rate (VRR)", version:"1.2.3", contract:"video-pacing/1", packaged:true},
                           {id:"core.transport", name:"Transport", version:"7.0.0-dev.0", contract:"transport/1", packaged:false},
                           {id:"core.legacy", name:"Legacy", contract:"example/9"}];
        const pane = openPlugins(state, 640, 480);
        const label = item("corePlugin_core.vrr");
        verify(label.visible && !label.activeFocusOnTab);
        verify(label.text.includes("Version 1.2.3") && label.text.includes("core.vrr"));
        verify(!lookup("pluginRow_core.vrr") && !lookup("corePlugin_core.transport"));
        verify(!item("pluginEmptyState").visible);
        pad("right"); pad("right"); focused("pluginTabCore"); pad("south");
        tryCompare(pane, "tab", "core");
        verify(item("corePlugin_core.transport").text.includes("Version 7.0.0-dev.0"));
        verify(item("corePlugin_core.legacy").text.includes("Version not reported"));
        pad("down"); focused("pluginSearch"); pad("down"); focused("corePlugin_core.vrr");
        pad("down"); focused("corePlugin_core.transport"); pad("south");
        compare(manager.calls.length, 1);
        const search = item("pluginSearch");
        for (const query of ["CORE.VRR", "1.2.3", "video-pacing", "refresh"]) {
            search.text = query;
            tryVerify(() => !!lookup("corePlugin_core.vrr") && !lookup("corePlugin_core.transport"));
        }
        search.text = "no match";
        tryCompare(item("pluginEmptyState"), "visible", true);
        pane.changeTab("installed");
        tryVerify(() => item("corePlugin_core.vrr").visible && !item("pluginEmptyState").visible);
    }
    function test_github_requirements_explain_ownership() {
        const state = snapshot();
        state.providers = [{id:"core.vrr.example", name:"Pacing example", version:"1.0.0",
            contract:"video-pacing/1", packaged:true, delegated:{"video-pacing":"core.vrr"},
            dependencyStatus:[{source:"https://github.com/example/vrr", requirement:"^1", optional:true,
                               status:"ready", version:"1.9.7"}]}];
        openPlugins(state,640,480);
        const label=item("pluginDependency_core.vrr.example");
        verify(label.visible && label.text.includes("example/vrr") && label.text.includes("1.9.7"));
        verify(!item("pluginRelease_core.vrr.example").visible);
        compare(manager.calls.length,1);
    }
    function test_plugins_that_want_the_same_thing_are_the_only_question() {
        const state = snapshot(), claim = "picture.effect";
        const id = name => "core.video-draw." + name;
        const layer = (name, title) => ({id: id(name), name: title, contract: "video-draw/1", packaged: true});
        state.providers = [layer("sharpen", "Sharpen"), layer("vignette", "Vignette"), layer("warm", "Warm colours"),
                           {id: "core.vrr", name: "VRR", contract: "video-pacing/1", packaged: true}];
        const pane = openPlugins(state);
        verify(!item("pluginChoices").visible); // nothing to decide, so nothing to see
        const options = [{id: id("sharpen"), runs: [id("sharpen")]},
                         {id: id("vignette"), runs: [id("vignette"), id("warm")]}, {id: id("warm"), runs: [id("warm")]}];
        const asked = (needed, active) => Object.assign({}, state, {choices: [{claim, title: "Picture effect", options, active, needed}]});
        manager.run("state", []);
        manager.finish({ok: true, state: asked(true, [])});
        // An open question shows on the first page too.
        tryCompare(item("pluginChoices"), "visible", true);
        verify(item("pluginChoiceHelp_" + claim).text.includes("None of them runs"));
        const pick = name => "pluginPick_" + claim + "_" + id(name);
        for (const name of ["sharpen", "vignette", "warm"]) verify(!item(pick(name)).selected);
        item(pick("sharpen")).forceActiveFocus();
        pad("down"); focused(pick("vignette"));
        pad("south");
        expectRequest("choose", [claim, id("vignette")]);
        verify(!item(pick("warm")).enabled); // one change at a time
        manager.finish({ok: true, state: asked(false, [id("vignette"), id("warm")]), message: "Choice saved for your next stream."});
        // Answered, so it moves to the Core page for good.
        tryCompare(item("pluginChoices"), "visible", false);
        pane.changeTab("core");
        tryCompare(item("pluginChoices"), "visible", true);
        verify(item(pick("vignette")).selected && !item(pick("warm")).selected);
        const requests = manager.calls.length;
        click(pick("vignette")); // already in use
        compare(manager.calls.length, requests);
        // Another program changed the plugins first.
        click(pick("sharpen"));
        manager.finish({ok: false, code: "stale_settings", message: "Reload and try again."});
        focused("pluginReload");
        verify(item(pick("vignette")).selected);
        manager.run("state", []);
        manager.finish({ok: true, state: asked(true, [id("warm")])});
        verify(item("pluginChoiceHelp_" + claim).text.includes("Warm colours runs until you pick"));
        item("pluginSearch").text = "warm";
        tryCompare(item("pluginChoices"), "visible", false);
    }
    function test_install_requires_real_reply_and_errors_are_local() {
        const a = row(), b = row({id: "test.summer", name: "Summer"});
        const pane = openPlugins(snapshot([], [a, b]));
        compare(pane.tab, "installed");
        click("pluginBrowseAvailable");
        tryCompare(pane, "tab", "available");
        click("pluginInstall_" + a.id);
        approveReview("picture brightness");
        expectRequest("install", [official, a.id]);
        manager.progress("verifying", -1);
        const notice = item("pluginFeedback_" + a.id);
        tryVerify(() => notice.visible && notice.text.toLowerCase().includes("verif"));
        compare(manager.installed.length, 0);
        const failure = "Package signature could not be verified.";
        manager.finish({ok: false, code: "signature", message: failure});
        tryVerify(() => notice.visible && notice.text.includes(failure));
        compare(manager.available.length, 2);
        click("pluginInstall_" + a.id);
        approveReview("picture brightness");
        expectRequest("install", [official, a.id]);
        manager.progress("downloading", 42);
        tryVerify(() => notice.text.includes("42"));
        manager.finish({ok: true, state: snapshot([row({status: "disabled"})], [b])});
        compare(pane.tab, "available");
        tryVerify(() => !lookup("pluginInstall_" + a.id));
        verify(item("pluginInstall_" + b.id).visible);
        compare(services.backend.activePluginIds, []);
        // Installing does not enable or start a stream.
        focused("pluginViewInstalled");
        pad("south");
        tryCompare(pane, "tab", "installed");
        focused("pluginRow_" + a.id);
        verify(item("pluginToggle_" + a.id).visible);
        compare(manager.calls.map(c => c.action), ["state", "install", "install"]);
    }
    function test_local_playback_explanation() {
        const a = row({installable: true, contract: "session-hooks/1"});
        openPlugins(snapshot([], [a]), 960, 540);
        click("pluginBrowseAvailable");
        click("pluginRow_" + a.id);
        tryCompare(item("pluginEditors"), "opened", true);
        const note = item("pluginLocalPlayback");
        verify(note.visible);
        verify(note.text.includes("sandbox") && note.text.includes("automatically"));
        verify(note.text.includes("video") && note.text.includes("audio"));
        verify(!note.text.includes("permission denied"));
    }
    function test_available_details_install_retry_and_focus() {
        const a = row({installable: true});
        const pane = openPlugins(snapshot([], [a]), 960, 540);
        click("pluginBrowseAvailable");
        click("pluginRow_" + a.id);
        const dialog = item("pluginEditors");
        tryCompare(dialog, "opened", true);
        focused("pluginInstall"); pad("south");
        expectRequest("install", [a.repo, a.id]);
        compare(manager.target, a.id);
        verify(!item("pluginCancel").enabled);
        pad("east"); verify(dialog.opened);
        manager.progress("verifying", -1);
        const feedback = item("pluginEditorFeedback");
        tryVerify(() => feedback.visible && feedback.text.toLowerCase().includes("verif"));
        const failure = "The package signature could not be verified.";
        manager.finish({ok: false, code: "signature", message: failure});
        tryCompare(feedback, "text", failure);
        verify(feedback.visible && dialog.opened);
        focused("pluginInstall"); pad("south");
        expectRequest("install", [a.repo, a.id]);
        manager.finish({ok: true, state: snapshot([row({status: "disabled"})])});
        tryCompare(dialog, "visible", false);
        compare(pane.tab, "available");
        focused("pluginViewInstalled"); pad("south");
        tryCompare(pane, "tab", "installed");
        focused("pluginRow_" + a.id);
        compare(manager.calls.map(c => c.action), ["state", "install", "install"]);
    }
    function test_narrow_controller_browsing_and_back_data() {
        return [{tag: "handheld", w: 960, h: 540}, {tag: "minimum", w: 640, h: 480}];
    }
    function test_narrow_controller_browsing_and_back(data) {
        const odd = row({id: "studio.future", name: "<b>Night</b> Display", icon: "https://studio.example/icon.svg",
                         category: "Experimental", installable: false, contract: "future/unknown/5", conflictingPreference: "", compatible: false, configurable: false,
                         reason: "Requires a newer launcher.", settings: []});
        const pane = openPlugins(snapshot([], [odd, row()]), data.w, data.h);
        focused("pluginTabInstalled");
        pad("right"); focused("pluginTabAvailable"); pad("south");
        tryCompare(pane, "tab", "available");
        pad("down"); focused("pluginSearch");
        pad("right"); focused("pluginFilter"); pad("left"); focused("pluginSearch");
        pad("south");
        const keyboard = item("consoleKeyboard");
        tryCompare(keyboard, "opened", true);
        keyboard.draftText = "Night";
        pad("up"); focused("keyboardDraft"); pad("south");
        tryCompare(keyboard, "visible", false);
        focused("pluginSearch");
        compare(item("pluginSearch").text, "Night");
        pad("down"); focused("pluginRow_" + odd.id);
        verify(!item("pluginInstall_" + odd.id).enabled);
        const result = app.activeFocusItem, flick = item("settingsContentFlick");
        verify(result.settingsHelp.includes(odd.reason));
        // The active row is actually inside the visible pane, not merely focused
        // offscreen. Geometry is in the pane's coordinates at both densities.
        const origin = result.mapToItem(flick, 0, 0);
        verify(origin.x >= 0 && origin.x + result.width <= flick.width + 1);
        verify(origin.y >= -1 && origin.y + result.height <= flick.height + 1);
        let titleFound = false, fallbackFound = false;
        function metadata(items) {
            for (const child of items) {
                if (child.text === odd.name) { compare(child.textFormat, Text.PlainText); titleFound = true; }
                if (child.name === odd.icon) { compare(child.resolvedName, "extension"); fallbackFound = true; }
                if (child.children) metadata(child.children);
            }
        }
        metadata(result.children);
        verify(titleFound && fallbackFound);
        pad("south");
        const dialog = item("pluginEditors");
        tryCompare(dialog, "opened", true);
        compare(dialog.screen, "details");
        const unavailable = item("pluginInstall"), issue = item("pluginDetailsIssue");
        verify(unavailable.visible && !unavailable.enabled);
        verify(issue.visible && issue.text.includes(odd.reason));
        mouseClick(unavailable);
        compare(manager.calls.length, 1);
        pad("east");
        tryCompare(dialog, "visible", false);
        focused("pluginRow_" + odd.id);
        compare(item("pluginSearch").text, "Night");
        pad("east");
        tryCompare(item("pluginSearch"), "text", "");
        pad("east");
        const rail = item("settingsCategoryList");
        tryCompare(rail.currentItem, "activeFocus", true);
        compare(rail.currentItem.text, "Plugins");
        compare(manager.calls.length, 1);
    }
    function test_channel_is_per_repository_plugin() {
        const a = row({status: "disabled", channel: "stable"});
        openPlugins(snapshot([a]));
        click("pluginChannel_" + a.id);
        expectRequest("channel", [a.id, a.repo, "pre-release"]);
        manager.finish({ok: true, state: snapshot([row({status: "disabled", channel: "pre-release"})])});
        tryVerify(() => item("pluginChannel_" + a.id).text.includes("Pre-Release"));
        click("pluginChannel_" + a.id);
        expectRequest("channel", [a.id, a.repo, "stable"]);
        manager.finish({ok: true, state: snapshot([a])});
    }
    function test_changed_permissions_require_approval() {
        const pin = "aa".repeat(32);
        const a = row({updateAvailable:true, latestVersion:"2.0", review:{contract:"controller/face-map/1", pin}});
        openPlugins(snapshot([a]));
        click("pluginUpdate_" + a.id);
        const dialog = item("pluginReview");
        tryCompare(dialog, "opened", true);
        pad("east");
        tryCompare(dialog, "visible", false);
        compare(manager.calls.length, 1);
        click("pluginUpdate_" + a.id);
        approveReview("controller");
        expectRequest("update", [a.id, pin]);
    }
    function test_enable_disable_and_update() {
        const a = row({status: "disabled", updateAvailable: true});
        openPlugins(snapshot([a]));
        click("pluginToggle_" + a.id);
        expectRequest("enable", [a.id]);
        compare(manager.installed[0].enabled, false);
        manager.finish({ok: true, state: snapshot([row({status: "enabled", enabled: true, updateAvailable: true})])});
        compare(services.backend.activePluginIds, []); // Enabled does not mean active.
        click("pluginUpdate_" + a.id);
        expectRequest("update", [a.id]);
        const refusal = "Disable Soft Light before updating.";
        manager.finish({ok: false, code: "conflict", message: refusal});
        tryVerify(() => item("pluginFeedback_" + a.id).text.includes(refusal));
        click("pluginToggle_" + a.id);
        expectRequest("disable", [a.id]);
        manager.finish({ok: true, state: snapshot([a])});
        click("pluginUpdate_" + a.id);
        expectRequest("update", [a.id]);
        manager.finish({ok: true, state: snapshot([row({status: "disabled", version: "1.1.0"})])});
        tryVerify(() => { const update = lookup("pluginUpdate_" + a.id); return !update || !update.visible; });
    }
    function test_browser_editable_linked_providers_are_installed() {
        const state = snapshot();
        const seat = {id:"core.multiseat", name:"Multiseat (Multiuser)", contract:"multiseat/1", packaged:false};
        const padSource = {id:"core.dualsense-guard", name:"DualSense Stick Guard", contract:"controller-source/1", packaged:false};
        state.providers = [seat, padSource, {id:"core.transport", name:"Transport", packaged:false}];
        const page = (p, key, label, value) => Object.assign({}, p, {
            revision:"ab".repeat(32), overridden:[], config:{[key]:value},
            settings:[{key, label, kind:"boolean", default:value}]});
        state.settings = {contract:"plugin-settings/1", pages:[
            page(seat, "enabled", "Enable Multiseat", true),
            page(padSource, "enabled", "Filter left-stick reversals", true)]};
        const browser = openBrowser(state, 1280, 800);
        compare(browser.items.length, 2);
        compare(browser.current.title, seat.name);
        pad("south"); focused("pluginEnabled"); pad("east"); focused("pluginBrowserControls");
        pad("down"); compare(browser.current.title, padSource.name);
        pad("south"); focused("pluginEnabled"); pad("south");
        pad("down"); focused("pluginSave"); pad("south");
        expectRequest("save-settings", [padSource.id, state.settings.pages[1].revision, JSON.stringify({enabled:false})]);
    }
    function test_browser_pad_install_enable_configure_and_return() {
        const plugin = row({installable:true});
        const browser = openBrowser(snapshot([], [plugin]), 960, 540);
        pad("r"); compare(browser.current.title, plugin.name);
        compare(browser.primary, "Install");
        pad("south"); approveReview(plugin.id); expectRequest("install", [official, plugin.id]);
        pad("south"); compare(manager.calls.length, 2);
        manager.finish({ok:true, state:snapshot([plugin])});
        tryCompare(browser, "primary", "Enable");
        compare(browser.current.title, plugin.name);
        pad("south"); expectRequest("enable", [plugin.id]);
        manager.finish({ok:true, state:snapshot([row({enabled:true})])});
        tryCompare(browser, "primary", "Disable");
        pad("west"); focused("pluginStrength");
        pad("right"); pad("east");
        focused("pluginBrowserControls");
        compare(browser.current.title, plugin.name);
        compare(manager.calls.length, 3);
        pad("east"); tryCompare(browser, "visible", false);
        tryCompare(item("settingsCategoryList").currentItem, "activeFocus", true);
        compare(app.route, "settings");
    }
    function test_browser_search_and_controller_back() {
        const browser = openBrowser(snapshot([], [row(), row({id:"test.other",name:"Night sky"})]));
        pad("r"); pad("north"); pad("south");
        const keyboard = item("consoleKeyboard");
        tryCompare(keyboard,"opened",true);
        keyboard.draftText = "Night"; pad("up"); focused("keyboardDraft"); pad("south");
        focused("pluginBrowserControls");
        tryCompare(browser.current, "title", "Night sky");
        compare(browser.items.length, 1);
        pad("east"); compare(browser.items.length, 2);
        pad("north"); verify(browser.menu); pad("east"); verify(!browser.menu);
        verify(browser.opened); compare(manager.calls.length, 1);
    }
    function test_core_settings_use_the_provider_schema_and_restore_focus() {
        const state = snapshot();
        const provider = {id: "core.video-filter.demo", name: "Test filter", contract: "video-filter/1", packaged: true};
        const id = provider.id;
        const page = Object.assign({}, provider, {
            revision: "cd".repeat(32), overridden: ["amount"], config: {enabled: true, mode: "Day", amount: 4},
            settings: [
                {key: "enabled", label: "Enable", kind: "boolean", default: true},
                {key: "mode", label: "Mode", kind: "choice", choices: ["Day", "Night"], default: "Day"},
                {key: "amount", label: "Amount", kind: "integer", min: 1, max: 10, default: 4}
            ]});
        state.providers = [provider];
        state.settings = {contract: "plugin-settings/1", pages: [page]};
        openPlugins(state, 960, 540);
        pad("right"); pad("right"); pad("south"); pad("down"); pad("down");
        focused("coreConfigure_" + id); pad("south");
        focused("pluginEnabled"); pad("south");
        focused("pluginEnabled"); pad("down"); focused("pluginMode");
        pad("right"); pad("down"); focused("pluginAmount");
        pad("south"); focused("pluginSave"); pad("south");
        // Preserve the explicit default pin when editing unrelated fields.
        const next = {enabled: false, mode: "Night", amount: 4};
        expectRequest("save-settings", [id, page.revision, JSON.stringify(next)]);
        const saved = Object.assign({}, page, {revision: "ad".repeat(32), config: next, overridden: Object.keys(next)});
        state.settings.pages = [saved];
        manager.finish({ok: true, state});
        focused("coreConfigure_" + id);
        pad("south"); focused("pluginEnabled");
        click("pluginDefaults"); pad("south");
        expectRequest("save-settings", [id, saved.revision, "{}"]);
        manager.finish({ok: true, state});
        focused("coreConfigure_" + id);
        verify(!lookup("pluginToggle_" + id));
    }
    function repairState(enabled, revision) {
        const provider = {id: "core.video-repair.fsr3", name: "FSR Frame Smoothing", contract: "video-repair/1", packaged: true};
        const page = Object.assign({}, provider, {
            revision: revision.repeat(32), invalid: false, overridden: ["enabled"], config: {enabled: enabled},
            settings: [{key: "enabled", label: "Enable FSR Frame Smoothing", kind: "boolean", default: false}]});
        const state = snapshot();
        state.providers = [provider];
        state.settings = {contract: "plugin-settings/1", pages: [page]};
        return state;
    }
    function test_repair_off_survives_back_save_and_video_uses_vrr_tolerance() {
        const id = "core.video-repair.fsr3";
        openPlugins(repairState(true, "aa"));
        click("coreConfigure_" + id);
        focused("pluginEnabled");
        compare(app.activeFocusItem.text, "On");
        pad("south");
        compare(app.activeFocusItem.text, "Off");
        pad("east");
        focused("pluginSave");
        compare(item("pluginCancel").text, "Discard");
        pad("south");
        expectRequest("save-settings", [id, "aa".repeat(32), "{}"]);
        manager.finish({ok: true, state: repairState(false, "bb")});
        tryCompare(item("pluginEditors"), "visible", false);
        tryVerify(() => item("corePlugin_" + id).text.includes("Off"));
        app.stepCategory(-8);
        const toggle = item("fsrJudderRepair");
        verify(toggle.visible && !toggle.checked && app.rowList().includes(toggle));
        compare(toggle.text, "FSR Frame Smoothing");
        verify(toggle.description.includes(Qt.platform.os === "linux" ? "OpenGL" : "Currently requires VRR"));
        if (Qt.platform.os === "linux")
            verify(toggle.description.includes("PyroWave uses Vulkan"));
        verify(!lookup("fsrRepairThreshold"));
        toggle.forceActiveFocus();
        pad("south");
        expectRequest("save-settings", [id, "bb".repeat(32), '{"enabled":true}']);
        verify(!toggle.checked);
        manager.finish({ok: true, state: repairState(true, "cc")});
        tryCompare(toggle, "checked", true);
        const vrr = item("enableVrr");
        if (!vrr.checked) vrr.activateSetting();
        const count = manager.calls.length;
        for (const tolerance of [250, 500, 1250, 2000]) {
            item("vrrTolerance").settingsCommitted(tolerance);
            compare(toggle.toleranceUs, tolerance);
            compare(services.backend.vrrSettings[""].split(",")[4], String(tolerance));
            verify(toggle.checked);
        }
        compare(manager.calls.length, count);
        click("fsrJudderRepair");
        expectRequest("save-settings", [id, "cc".repeat(32), '{"enabled":false}']);
        verify(toggle.checked);
        manager.finish({ok: true, state: repairState(false, "dd")});
        tryCompare(toggle, "checked", false);
        compare(item("vrrTolerance").value, 2000);
        compare(services.backend.requests, 0);
    }
    function test_repair_failed_write_reloads_without_replaying_and_missing_plugin_hides_row() {
        openPlugins(repairState(true, "aa"));
        app.stepCategory(-8);
        click("fsrJudderRepair");
        manager.initial = repairState(true, "bb");
        manager.finish({ok: false, code: "stale_settings", message: "Please reload."});
        tryCompare(manager, "busy", false);
        compare(manager.calls.map(c => c.action), ["state", "save-settings", "state"]);
        verify(item("fsrJudderRepair").checked);
        manager.initial = snapshot();
        manager.run("state", []);
        tryCompare(manager, "busy", false);
        verify(!item("fsrJudderRepair").visible);
        verify(!app.settingGroups()[0].includes(item("fsrJudderRepair")));
    }
    function test_managed_edit_uses_settings_revision_and_rejects_stale_snapshot() {
        const a = row({status: "disabled"});
        const state = snapshot([a]);
        const page = Object.assign({}, a, {overridden: [], revision: "ed".repeat(32)});
        state.settings = {contract: "plugin-settings/1", pages: [page]};
        openPlugins(state);
        click("pluginConfig_" + a.id);
        focused("pluginStrength");
        const strength = app.activeFocusItem;
        pad("right"); pad("south"); pad("south");
        expectRequest("save-settings", [a.id, page.revision, JSON.stringify({strength: 66})]);
        manager.finish({ok: false, code: "stale_settings", message: "Reload before saving."});
        tryCompare(item("pluginEditorFeedback"), "text", "Reload before saving.");
        focused("pluginSave");
        compare(item("pluginSave").text, "Reload");
        compare(strength.value, 66);
        verify(!strength.enabled);
        const fresh = Object.assign({}, page, {revision: "aa".repeat(32), config: {strength: 42}});
        manager.initial = Object.assign({}, state, {settings: {contract: "plugin-settings/1", pages: [fresh]}});
        pad("south");
        focused("pluginStrength");
        compare(manager.calls.map(c => c.action), ["state", "save-settings", "state"]);
        compare(app.activeFocusItem.value, 42);
        pad("right"); pad("south"); pad("south");
        expectRequest("save-settings", [a.id, fresh.revision, JSON.stringify({strength: 43})]);
        manager.finish({ok: true, state});
    }
    function test_controller_edit_cancel_save_and_restore_focus() {
        const a = row({status: "disabled"});
        openPlugins(snapshot([a]), 960, 540);
        click("pluginConfig_" + a.id);
        const dialog = item("pluginEditors");
        tryCompare(dialog, "opened", true);
        focused("pluginStrength");
        compare(app.activeFocusItem.value, 65);
        pad("left"); compare(app.activeFocusItem.value, 64);
        pad("east");
        tryCompare(dialog, "visible", false);
        focused("pluginConfig_" + a.id);
        compare(manager.calls.length, 1);
        pad("south");
        focused("pluginStrength");
        compare(app.activeFocusItem.value, 65);
        pad("right"); compare(app.activeFocusItem.value, 66);
        click("pluginSave");
        expectRequest("configure", [a.id, JSON.stringify({strength: 66})]);
        const failure = "Could not save settings. Please retry.";
        manager.finish({ok: false, code: "busy", message: failure});
        tryCompare(item("pluginEditorFeedback"), "text", failure);
        focused("pluginStrength");
        compare(app.activeFocusItem.value, 66); // Keep the unsaved draft on error.
        pad("south"); focused("pluginSave"); pad("south");
        expectRequest("configure", [a.id, JSON.stringify({strength: 66})]);
        manager.finish({ok: true, state: snapshot([row({status: "disabled", config: {strength: 66}})])});
        tryCompare(dialog, "visible", false);
        focused("pluginConfig_" + a.id);
        pad("south");
        focused("pluginStrength");
        compare(app.activeFocusItem.value, 66);
    }
    function test_uninstall_confirmation_and_dependency_protection() {
        const a = row({status: "enabled", enabled: true}), b = row({id: "test.other", name: "Other Plugin"});
        openPlugins(snapshot([a, b]));
        click("pluginRow_" + a.id);
        const dialog = item("pluginEditors");
        tryCompare(dialog, "opened", true);
        focused("pluginCancel");
        pad("down"); focused("pluginUninstall"); pad("south");
        tryCompare(dialog, "screen", "remove");
        focused("pluginCancel"); pad("south");
        tryCompare(dialog, "screen", "details");
        focused("pluginUninstall");
        compare(manager.calls.length, 1);
        pad("south"); focused("pluginCancel");
        click("pluginRemove");
        expectRequest("uninstall", [a.id]);
        pad("east");
        verify(dialog.opened); // Cannot cancel a mutation already in flight.
        const reason = "Another enabled plugin depends on Soft Light.";
        manager.finish({ok: false, code: "dependency", message: reason});
        tryCompare(item("pluginEditorFeedback"), "text", reason);
        compare(manager.installed.length, 2);
        click("pluginRemove");
        expectRequest("uninstall", [a.id]);
        manager.finish({ok: true, state: snapshot([b], [row()])});
        tryCompare(dialog, "visible", false);
        tryVerify(() => !lookup("pluginToggle_" + a.id));
        verify(item("pluginRow_" + b.id).visible);
    }
    function test_stackable_filter_and_grayscale_can_be_enabled_together() {
        const ordinary = row({status: "disabled", conflictingPreference: ""});
        const mono = app.settingGroups()[0].find(item => item.text === "Grayscale");
        verify(!!mono);
        mono.checked = true;
        openPlugins(snapshot([ordinary]));
        const toggle = item("pluginToggle_" + ordinary.id);
        verify(toggle.enabled);
        click(toggle.objectName);
        expectRequest("enable", [ordinary.id]);
        verify(mono.checked);
    }

    function test_preferences_gate_enable_not_disable_or_stream_state() {
        const a = row({status: "disabled"});
        const mono = app.settingGroups()[0].find(item => item.text === "Grayscale");
        verify(!!mono);
        mono.checked = true;
        openPlugins(snapshot([a]));
        const toggle = item("pluginToggle_" + a.id);
        verify(!toggle.enabled);
        verify(toggle.settingsHelp.includes("Grayscale"));
        mono.checked = false;
        tryCompare(toggle, "enabled", true);
        click(toggle.objectName);
        expectRequest("enable", [a.id]);
        manager.finish({ok: true, state: snapshot([row({status: "enabled", enabled: true})])});
        mono.checked = true;
        tryCompare(toggle, "enabled", true); // Can always recover by disabling.
        verify(toggle.settingsHelp.includes("Grayscale"));
        const status = item("pluginLifecycle_" + a.id);
        verify(!status.text.includes("Next stream")); // A blocking conflict prevents loading.
        mono.checked = false;
        tryCompare(status, "text", "Next stream");
        services.backend.activePluginIds = [a.id];
        services.backend.activePluginRevisions = { [a.id]: "12".repeat(32) };
        tryCompare(status, "text", "Changes apply next stream");
        services.backend.activePluginRevisions = { [a.id]: a.revision };
        tryCompare(status, "text", "In this stream");
        click(toggle.objectName);
        expectRequest("disable", [a.id]);
        manager.finish({ok: true, state: snapshot([a])});
        // Disabling affects future streams, not the current session.
        tryCompare(status, "text", "In this stream");
        services.backend.activePluginIds = [];
        services.backend.activePluginRevisions = ({});
        tryVerify(() => !status.text.includes("In this stream"));
    }
    function test_unknown_side_effect_requires_state_reload() {
        const a = row();
        openPlugins(snapshot([], [a]));
        click("pluginBrowseAvailable");
        click("pluginInstall_" + a.id);
        approveReview("picture brightness");
        expectRequest("install", [official, a.id]);
        const message = "Timed out. Reload to check your collection.";
        manager.finish({ok: false, code: "timeout", message});
        tryCompare(item("pluginNotice"), "text", message);
        compare(manager.installed.length, 0);
        // The initial reply was lost. Only a local state read can tell the UI
        // the transaction actually committed; don't silently retry the write.
        manager.initial = snapshot([row({status: "disabled"})]);
        click("pluginReload");
        tryCompare(manager, "busy", false);
        compare(manager.calls.map(c => c.action), ["state", "install", "state"]);
        click("pluginTabInstalled");
        verify(item("pluginToggle_" + a.id).visible);
    }
    function test_desktop_search_filters_across_pages() {
        const many = [];
        for (let n = 0; n < 30; n++) many.push(row({id: "studio.id" + n,
            name: n === 29 ? "Night Sky" : "Light " + n, compatible: n !== 29,
            reason: n === 29 ? "Platform not supported" : ""}));
        manager.initial = snapshot([], many);
        app.navigate("settings");
        const rail = item("settingsCategoryList");
        tryCompare(rail.currentItem, "activeFocus", true);
        app.stepCategory(app.categories.indexOf("Plugins"));
        tryCompare(manager, "loaded", true);
        const pane = item("pluginSettings");
        verify(pane.desktop);
        click("pluginBrowseAvailable");
        verify(!lookup("pluginRow_studio.id29"));
        click("pluginNextPage");
        verify(item("pluginRow_studio.id29").visible);
        click("pluginPreviousPage");
        click("pluginSearch");
        for (const k of [Qt.Key_N, Qt.Key_I, Qt.Key_G, Qt.Key_H, Qt.Key_T]) keyClick(k);
        // Text editing in the desktop layout, not a request for an OSK.
        keyClick(Qt.Key_Space); keyClick(Qt.Key_S);
        tryCompare(item("pluginSearch"), "text", "night s");
        tryVerify(() => !!lookup("pluginRow_studio.id29") && !lookup("pluginRow_studio.id1"));
        keyClick(Qt.Key_Tab); focused("pluginFilter");
        keyClick(Qt.Key_Return);
        tryVerify(() => item("pluginClearFilters").visible && !lookup("pluginRow_studio.id29"));
        click("pluginClearFilters");
        tryCompare(item("pluginSearch"), "text", "");
        verify(item("pluginRow_studio.id0").visible);
        compare(manager.calls.length, 1);
    }
    function test_local_zip_version_preview_data() {
        return [{tag: "stable", channel: "stable", selector: "zip", label: "Stable", version: "1.1.0"},
                {tag: "preview", channel: "pre-release", selector: "zip-prerelease", label: "Pre-Release", version: "1.2.0-rc.1"}];
    }
    function test_local_zip_version_preview(data) {
        const pane = openPlugins(snapshot());
        click("pluginTabAvailable");
        click("pluginAddRepository");
        const dialog = item("pluginEditors");
        tryCompare(dialog, "opened", true);
        verify(item("releaseChannel").visible);
        if (data.channel === "pre-release") click("releaseChannel");
        verify(item("releaseChannel").text.includes(data.label));
        const zip = "file:///tmp/Plugin%20Library.zip";
        item("pluginSourcePane").previewZip(zip);
        expectRequest("preview", [zip, data.selector]);
        const release = Object.assign(repo("zip:" + "ab".repeat(32)), {
            pin: "f1".repeat(32), label: "Plugin Library.zip", channel: data.channel,
            items: [row({version: data.version, channel: data.channel})]
        });
        manager.finish({ok: true, preview: release});
        tryCompare(dialog, "screen", "trust");
        verify(item("reviewedPluginVersion").text.includes(data.version + " · " + data.label));
        verify(item("reviewedPluginAccess").visible);
        verify(item("reviewedPluginAccess").text.includes("picture brightness"));
        click("repoTrust");
        expectRequest("install-release", [zip, data.selector, release.pin, lutId]);
        manager.finish({ok: true, state: snapshot([row({repo: release.address, version: data.version, channel: data.channel})])});
        tryCompare(pane, "tab", "installed");
        focused("pluginRow_" + lutId);
        verify(item("pluginChannel_" + lutId).text.includes(data.label));
    }
    function test_github_release_preview_and_install() {
        const pane = openPlugins(snapshot());
        click("pluginTabAvailable");
        click("pluginAddRepository");
        const dialog = item("pluginEditors");
        tryCompare(dialog, "opened", true);
        const url = "https://github.com/studio/catalog";
        item("repoAddress").text = url;
        verify(item("releaseChannel").text.includes("Stable"));
        click("releaseChannel");
        click("repoPreview");
        expectRequest("preview", [url, "prerelease"]);
        const release = Object.assign(repo("release:" + url), {pin: "f1".repeat(32), label:"v2 · Pre-Release",
            channel: "pre-release", items: [{name:"First", id:"test.first", version:"1.0.0", channel:"stable"}, row()]});
        manager.finish({ok:true, preview:release});
        tryCompare(dialog, "screen", "trust");
        verify(item("repoFingerprint").visible);
        verify(item("reviewedPluginVersion").text.includes("1.0.0 · Stable"));
        click("releaseNextPlugin");
        click("repoTrust");
        expectRequest("install-release", [url, "prerelease", release.pin, lutId]);
        verify(!item("releaseNextPlugin").enabled);
        manager.finish({ok:true, state:snapshot([row({repo:release.address})], [], [repo(official),release])});
        tryCompare(pane, "tab", "installed");
    }

    function test_repository_preview_cancel_and_trust() {
        const address = "https://studio.example/plugins", third = repo(address);
        const pane = openPlugins(snapshot());
        click("pluginTabRepositories");
        tryCompare(pane, "tab", "repositories");
        click("pluginAddRepository");
        const dialog = item("pluginEditors"), field = item("repoAddress");
        tryCompare(dialog, "opened", true);
        focused("repoAddress");
        pad("south");
        const keyboard = item("consoleKeyboard");
        tryCompare(keyboard, "opened", true);
        keyboard.draftText = address;
        pad("up"); focused("keyboardDraft"); pad("south");
        tryCompare(keyboard, "visible", false);
        compare(field.text, address);
        click("repoPreview");
        expectRequest("preview", [address]);
        pad("east");
        tryCompare(dialog, "visible", false);
        compare(manager.code, "cancelled");
        compare(manager.repositories.length, 1);
        click("pluginAddRepository");
        field.text = address;
        click("repoPreview");
        expectRequest("preview", [address]);
        manager.finish({ok: true, preview: third});
        tryCompare(dialog, "screen", "trust");
        focused("pluginCancel");
        compare(manager.repositories.length, 1);
        compare(item("reviewedRepoAddress").text, address);
        verify(!item("repoFingerprint").visible);
        click("repoAdvanced");
        verify(item("repoFingerprint").visible && item("repoFingerprint").text.includes(third.fingerprint));
        click("pluginCancel");
        verify(!manager.calls.some(c => c.action === "trust"));
        if (!dialog.visible) click("pluginAddRepository");
        tryCompare(dialog, "screen", "address");
        field.text = address;
        click("repoPreview");
        expectRequest("preview", [address]);
        manager.finish({ok: true, preview: third});
        tryCompare(dialog, "screen", "trust");
        click("repoTrust");
        expectRequest("trust", [address, third.fingerprint]);
        const refusal = "Repository identity changed since preview. Check the address.";
        manager.finish({ok: false, code: "identity_changed", message: refusal});
        tryCompare(dialog, "screen", "address");
        tryCompare(item("pluginEditorFeedback"), "text", refusal);
        focused("repoAddress");
        verify(!lookup("repoTrust"));
        click("repoPreview");
        expectRequest("preview", [address]);
        const reviewed = Object.assign({}, third, {fingerprint: "55".repeat(32)});
        manager.finish({ok: true, preview: reviewed});
        click("repoTrust");
        expectRequest("trust", [address, reviewed.fingerprint]);
        manager.finish({ok: true, state: snapshot([], [], [repo(official), reviewed])});
        tryCompare(dialog, "visible", false);
        click("pluginRefresh_" + address);
        expectRequest("refresh", [address]);
        const failure = "Repository key changed. Review its identity.";
        manager.finish({ok: false, code: "key_changed", message: failure});
        tryVerify(() => item("pluginFeedback_" + address).text.includes(failure));
        compare(manager.repositories[1].fingerprint, reviewed.fingerprint);
    }
}
