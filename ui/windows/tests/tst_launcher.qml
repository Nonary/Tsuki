import QtQuick
import QtTest
import QtQuick.Controls
import ".."

LauncherMocks {
    Main {
        id: launcher
        launcherPreferences: prefs
        launcherUpdates: releaseCheck
        TestCase {
            name: "Launcher"
            when: windowShown
            function test_authenticated_routes() {
                compare(launcher.route, "pcs");
                discovery.candidate("192.0.2.1", "PC");
                compare(backend.requests, 0);
                launcher.browse("192.0.2.1");
                compare(backend.command, "ui-library-v3");
                backend.snapshot("PC", [
                    {
                        appid: "4294967294",
                        name: "Game",
                        running: false,
                        hidden: false,
                        boxart: ""
                    }
                ], "4294967294");
                backend.done(true);
                launcher.showDetails("4294967294");
                tryCompare(launcher, "modalOpen", true);
                launcher.navigate("pcs");
                compare(launcher.route, "library");
                discovery.candidate("192.0.2.2", "PC");
                compare(launcher.endpoint, "192.0.2.1");
                launcher.requestActivate();
                tryCompare(launcher, "active", true);
                wait(100);
                keyClick(Qt.Key_Escape);
                tryCompare(launcher, "modalOpen", false);
                launcher.play("4294967294");
                launcher.play("4294967294");
                compare(backend.requests, 2);
                backend.streamConnected();
                compare(launcher.visible, false);
                backend.done(true);
                compare(launcher.visible, true);
                compare(backend.command, "refresh-library");
                backend.done(false);
                launcher.browse("192.0.2.2");
                backend.message("certificate changed");
                backend.done(false);
                compare(launcher.libraryState, "Games unavailable");
                compare(launcher.hostName, "");
                launcher.play("4294967294");
                compare(backend.requests, 4);
                launcher.navigate("settings");
                launcher.back();
                compare(launcher.route, "library");
                launcher.back();
                compare(launcher.route, "pcs");
            }
            function sample(family, button, id = 1) {
                fakeDevices.sample(launcher, id, family, button);
            }
            function pad(button, family = "xbox", id = 1) {
                sample(family, "", id);
                sample(family, button, id);
            }
            function activateFixture() {
                // Fake devices deliver input samples, not hardware connection events.
                prefs.controllerFullscreen = false;
                launcher.gamepadConnected = true;
                launcher.requestActivate();
                tryCompare(launcher, "active", true);
                fakeDevices.reset(launcher);
            }
            function openPadSettings() {
                launcher.selectHost("");
                launcher.category = 0;
                launcher.navigate("pcs");
                pad("r"); // The opening input determines desktop vs controller settings.
                tryCompare(launcher, "route", "settings");
                tryCompare(findChild(launcher, "settingsCategoryList").currentItem, "activeFocus", true);
            }
            function cleanup() {
                launcher.gamepadConnected = false;
                LauncherNavigation.inputMethod = "keyboard";
            }
            function test_input_family_labels_data() {
                return [
                    {tag: "xbox", family: "xbox", labels: ["A", "B", "X", "Y", "LB / RB"]},
                    {tag: "playstation", family: "playstation", labels: ["×", "○", "□", "△", "L1 / R1"]},
                    {tag: "nintendo", family: "nintendo", labels: ["B", "A", "Y", "X", "L / R"]},
                    {tag: "generic", family: "standard", labels: ["A", "B", "X", "Y", "LB / RB"]}
                ];
            }
            function test_input_family_labels(data) {
                const commands = ["confirm", "back", "options", "done", "sections"];
                LauncherNavigation.inputMethod = "keyboard";
                compare(LauncherNavigation.label("confirm", false), "Enter");
                compare(LauncherNavigation.padAction(data.family, "south", false), "confirm");
                compare(LauncherNavigation.padAction(data.family, "east", true), "confirm");
                compare(LauncherNavigation.padAction(data.family, "south", true), "back");
                compare(LauncherNavigation.padAction(data.family, "west", true), "done");
                compare(LauncherNavigation.padAction(data.family, "north", true), "options");
                compare(commands.map(a => LauncherNavigation.label(a, false)), data.labels);
                compare(commands.map(a => LauncherNavigation.label(a, true)),
                        [data.labels[1], data.labels[0], data.labels[3], data.labels[2], data.labels[4]]);
            }
            function test_devices_nested_modal_and_focus_return() {
                if (typeof fakeDevices === "undefined") skip("Run with the input.pro fake-device runner");
                activateFixture();
                launcher.selectHost("");
                launcher.route = "pcs";
                launcher.focusPage();
                const pcList = findChild(launcher.contentItem, "pcList");
                const add = pcList.footerItem;
                tryCompare(launcher, "activeFocusItem", add);
                fakeDevices.physical(launcher, true);
                compare(add.focusVisible, false);
                fakeDevices.physical(launcher, false);
                compare(add.focusVisible, true);
                compare(launcher.controllerLabel("confirm"), "Enter");
                const addr = findChild(launcher.contentItem, "addPcDialog");
                const before = backend.requests;
                pad("south", "nintendo");
                tryCompare(addr, "opened", true);
                compare(launcher.controllerLabel("confirm"), "B");
                const field = launcher.activeFocusItem;
                verify(field.addressInput);
                sample("nintendo", "south"); // same held button cannot open the OSK
                wait(20);
                compare(launcher.visibleModalCount, 1);
                sample("nintendo", "");
                compare(launcher.visibleModalCount, 1);
                pad("south", "nintendo");
                tryCompare(launcher, "visibleModalCount", 2);
                const keyboard = findChild(launcher.contentItem, "consoleKeyboard");
                tryCompare(keyboard, "opened", true);
                compare(backend.requests, before);
                add.forceActiveFocus(); // simulate a background view requesting focus
                discovery.candidate("192.0.2.22", "During modal");
                pad("r", "nintendo");
                compare(launcher.route, "pcs");
                verify(launcher.activeFocusItem !== add);
                keyboard.draftText = "192.0.2.50";
                pad("north", "nintendo"); // Done commits the OSK draft only
                tryCompare(launcher, "visibleModalCount", 1);
                tryCompare(launcher, "activeFocusItem", field);
                compare(field.text, "192.0.2.50");
                compare(backend.requests, before);
                pad("east", "nintendo");
                tryCompare(launcher, "modalOpen", false);
                tryCompare(launcher, "activeFocusItem", add);
                compare(backend.requests, before);
                pad("r", "playstation");
                tryCompare(launcher, "route", "settings");
                compare(launcher.controllerLabel("sections"), "L1 / R1");
                fakeDevices.physical(launcher, false);
                keyClick(Qt.Key_Escape);
                tryCompare(launcher, "route", "pcs");
                compare(launcher.controllerLabel("confirm"), "Enter");
            }
            function test_devices_pc_pointer_and_fallback() {
                if (typeof fakeDevices === "undefined") skip("Run with the input.pro fake-device runner");
                activateFixture();
                launcher.selectHost("");
                launcher.route = "pcs";
                launcher.focusPage();
                const pcList = findChild(launcher.contentItem, "pcList");
                discovery.candidate("192.0.2.31", "Pointer fixture");
                tryVerify(() => pcList.itemAtIndex(0) !== null);
                const tile = pcList.itemAtIndex(0);
                const add = pcList.footerItem;
                const before = backend.requests;
                fakeDevices.physical(launcher, true);
                mouseClick(tile, 30, 30);
                verify(tile.selected);
                compare(launcher.activeFocusItem, add);
                compare(backend.requests, before);
                pad("left"); // Add PC → a PC tile, without activating either
                verify(launcher.activeFocusItem !== add);
                const origin = launcher.activeFocusItem;
                pad("west");
                const menu = findChild(launcher.contentItem, "pcActions");
                tryCompare(menu, "opened", true);
                pad("down");
                compare(launcher.modalOpen, true);
                origin.visible = false;
                pad("east");
                tryCompare(launcher, "modalOpen", false);
                tryVerify(() => launcher.activeFocusItem && launcher.activeFocusItem.visible);
                verify(launcher.activeFocusItem !== origin);
                origin.visible = true;
                compare(backend.requests, before);
                launcher.selectHost("");
            }
            function test_devices_pointer_tiles_and_playback_handoff() {
                if (typeof fakeDevices === "undefined") skip("Run with the input.pro fake-device runner");
                activateFixture();
                backend.input = {swapPad: true};
                launcher.browse("192.0.2.40");
                backend.snapshot("PC", [
                    {appid: "1", name: "First", running: false, hidden: false, boxart: ""},
                    {appid: "2", name: "Second", running: false, hidden: false, boxart: ""}
                ], "1");
                backend.done(true);
                const shelf = findChild(launcher.contentItem, "allGamesShelf");
                tryCompare(shelf, "activeFocus", true);
                const tile = shelf.itemAtIndex(1);
                const before = backend.requests;
                fakeDevices.physical(launcher, true);
                mouseClick(tile, tile.width / 2, tile.height / 2);
                compare(shelf.currentApp().appid, "2");
                compare(backend.requests, before);
                mouseClick(tile, tile.width / 2, tile.height / 2, Qt.RightButton);
                const details = findChild(launcher.contentItem, "gameDetails");
                tryCompare(details, "opened", true);
                compare(launcher.detailId, "2");
                pad("south", "playstation"); // swapped Back
                tryCompare(launcher, "modalOpen", false);
                tryCompare(shelf, "activeFocus", true);
                compare(launcher.controllerLabel("confirm"), "○");
                compare(launcher.controllerLabel("options"), "△");
                pad("north", "playstation"); // swapped Options
                tryCompare(details, "opened", true);
                pad("east", "playstation"); // swapped Confirm: Play from details
                tryCompare(launcher, "task", "stream");
                compare(backend.requests, before + 1);
                compare(backend.lastArgs[0], "2");
                pad("south", "xbox"); // stream owns input, including during start
                compare(launcher.controllerLabel("confirm"), "○");
                backend.streamConnected();
                compare(launcher.visible, false);
                backend.done(true);
                compare(backend.command, "refresh-library");
                backend.snapshot("PC", [
                    {appid: "1", name: "First", running: false, hidden: false, boxart: ""},
                    {appid: "2", name: "Second", running: true, hidden: false, boxart: ""}
                ], "2");
                backend.done(true);
                tryCompare(launcher, "active", true);
                sample("xbox", "south"); // held through handoff, still not Back
                compare(launcher.route, "library");
                compare(backend.requests, before + 2);
                pad("south"); // release and press Back again
                tryCompare(launcher, "route", "pcs");
                backend.input = ({});
            }
            function test_devices_settings_picker() {
                if (typeof fakeDevices === "undefined") skip("Run with the input.pro fake-device runner");
                activateFixture();
                openPadSettings();
                const confirm = findChild(launcher, "footerConfirm");
                tryCompare(confirm, "visible", true);
                compare(confirm.keyLabel, "A");
                compare(findChild(launcher, "settingsFilter").visible, false);
                compare(findChild(launcher, "desktopSettingsDone").visible, false);
                const help = findChild(launcher, "helpPanel");
                const back = findChild(launcher, "footerBack");
                const options = findChild(launcher, "footerOptions");
                tryCompare(help, "visible", true);
                compare(back.visible, true);
                compare(back.keyLabel, "B");
                compare(options.visible, false);
                pad("down");
                compare(launcher.category, 1);
                pad("right");
                const channels = findChild(launcher.contentItem, "audioChannels");
                tryCompare(channels, "activeFocus", true);
                compare(confirm.text, "Change");
                compare(options.visible, true);
                compare(options.text, "Help");
                compare(options.keyLabel, "X");
                pad("west");
                tryCompare(launcher, "modalOpen", true);
                compare(back.visible, false);
                pad("east");
                tryCompare(channels, "activeFocus", true);
                pad("south");
                tryCompare(channels.popup, "opened", true);
                pad("r"); // shoulders may not switch page under a picker
                compare(launcher.route, "settings");
                pad("down");
                pad("south");
                tryCompare(channels.popup, "visible", false);
                compare(channels.currentIndex, 1);
                tryCompare(channels, "activeFocus", true);
                pad("down");
                const checkbox = launcher.activeFocusItem;
                verify(checkbox.text.indexOf("Mute host") === 0);
                const checked = checkbox.checked;
                pad("south");
                compare(checkbox.checked, !checked);
                pad("east");
                compare(launcher.category, 1);
                pad("east");
                tryCompare(launcher, "route", "pcs");
            }
            function test_devices_interface_picker() {
                if (typeof fakeDevices === "undefined") skip("Run with the input.pro fake-device runner");
                activateFixture();
                openPadSettings();
                launcher.category = 4;
                const language = findChild(launcher, "launcherLanguage");
                tryCompare(language, "visible", true);
                wait(0);
                language.forceActiveFocus();
                pad("south");
                tryCompare(language.popup, "opened", true);
                pad("r");
                compare(launcher.route, "settings");
                pad("down");
                pad("south");
                tryCompare(language.popup, "visible", false);
                compare(prefs.language, "de");
                prefs.language = "auto";
                launcher.navigate("pcs");
            }
            function test_sdl_virtual_gamepad() {
                if (typeof fakeDevices === "undefined" || !fakeDevices.hasSdl()) skip("Requires the SDL3 fake-device runner");
                verify(fakeDevices.sdlVirtualPad());
            }
            function test_direct_launch_only_on_explicit_entry() {
                const game = {
                    appid: "123",
                    name: "Test",
                    running: false,
                    hidden: false,
                    boxart: ""
                };
                backend.directId = game.appid;
                for (let flags of [[true, false], [false, true], [false, false]]) {
                    let before = backend.requests;
                    launcher.browse("192.0.2.7", flags[0], flags[1]);
                    backend.snapshot("PC", [game], "");
                    backend.done(true);
                    if (flags[0] || flags[1])
                        compare(backend.requests, before + 1);
                    else {
                        compare(backend.requests, before + 2);
                        compare(backend.command, "stream");
                        backend.done(false);
                        compare(backend.command, "refresh-library");
                        backend.done(false);
                    }
                }
                backend.directId = "";
            }
            function test_z_interface_and_about() {
                launcher.navigate("settings");
                launcher.requestActivate();
                tryCompare(launcher, "active", true);
                wait(0); // Flush navigate()'s deferred focus before entering the rail.
                launcher.category = 4;
                let language = findChild(launcher, "launcherLanguage");
                let mode = findChild(launcher, "launcherDisplayMode");
                tryCompare(language, "visible", true);
                compare(language.currentValue, "auto");
                language.forceActiveFocus();
                keyClick(Qt.Key_Right);
                compare(language.activeFocus, true);
                compare(language.currentValue, "auto");
                keyClick(Qt.Key_Return);
                tryCompare(launcher, "modalOpen", true);
                keyClick(Qt.Key_PageDown);
                compare(launcher.route, "settings");
                keyClick(Qt.Key_Down);
                keyClick(Qt.Key_Escape);
                tryCompare(launcher, "modalOpen", false);
                compare(prefs.language, "auto");
                language.forceActiveFocus();
                keyClick(Qt.Key_Return);
                tryCompare(launcher, "modalOpen", true);
                keyClick(Qt.Key_Down);
                keyClick(Qt.Key_Return);
                tryCompare(launcher, "modalOpen", false);
                compare(prefs.language, "de");
                tryCompare(language, "activeFocus", true);
                keyClick(Qt.Key_Down);
                tryCompare(mode, "activeFocus", true);
                keyClick(Qt.Key_F11);
                tryCompare(launcher, "visibility", Window.FullScreen);
                compare(prefs.displayMode, "windowed");
                keyClick(Qt.Key_F11);
                tryCompare(launcher, "visibility", Window.Windowed);
                keyClick(Qt.Key_Left);
                compare(mode.activeFocus, false);
                compare(prefs.displayMode, "windowed");

                launcher.openBuiltInSettings("plugins");
                compare(launcher.category, 8);
                launcher.openBuiltInSettings("updates");
                compare(launcher.category, 7);
                let update = findChild(launcher, "launcherUpdate");
                let dismiss = findChild(launcher, "launcherDismissUpdate");
                tryCompare(update, "visible", true);
                compare(dismiss.visible, false);
                update.forceActiveFocus();
                keyClick(Qt.Key_Return);
                keyClick(Qt.Key_Return);
                compare(releaseCheck.requests, 1);
                releaseCheck.stateName = "Available";
                compare(update.text, "Download update 7.0.0");
                keyClick(Qt.Key_Return);
                compare(releaseCheck.downloads, 1);
                keyClick(Qt.Key_Down);
                tryCompare(dismiss, "activeFocus", true);
                keyClick(Qt.Key_Return);
                compare(dismiss.visible, false);
                tryCompare(update, "activeFocus", true);
            }
        }
    }
}
