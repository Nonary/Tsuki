import QtQuick
import QtQuick.Controls as Controls
import QtTest
import ".."

// Input to plugin_library_live.cpp only. This suite never assigns manager state,
// invokes actions directly, spoofs active focus, or renders substitute delegates.
Item {
    Main {
        id: shell
        launcherPreferences: prefs
        launcherUpdates: releaseCheck
        TestCase {
            name: "PluginLibraryLive"
            when: windowShown
            readonly property var manager: backend.plugins
            readonly property string shadow: "tsuki.shadow-lift"
            readonly property string southpaw: "tsuki.southpaw"
            readonly property string dusk: "studio.dusk-contrast"
            function size(w,h) {
                shell.width = w; shell.height = h;
                tryCompare(shell, "width", w); tryCompare(shell, "height", h);
                wait(160);
            }
            function shot(name, settle) {
                waitForPolish(shell.contentItem);
                wait(settle === undefined ? 140 : settle);
                const image = grabImage(shell.contentItem);
                compare(image.width, shell.width); compare(image.height, shell.height);
                image.save(name + ".png");
                console.info("Live frame:", name, image.width, image.height);
            }
            function pad(button) {
                verify(live.pressPad(button), "SDL failed to deliver " + button);
                compare(LauncherNavigation.inputMethod, "controller"); wait(45);
            }
            function keyboard(key, mods) {
                keyClick(key, mods || Qt.NoModifier); wait(28);
            }
            function focusName() { return shell.activeFocusItem ? shell.activeFocusItem.objectName : "<none>"; }
            function focused(name) {
                tryVerify(() => focusName() === name, 1000, "Expected focus on " + name + "; was " + focusName());
            }
            function obj(name) {
                // Repeater delegates can be visual children without being QObject
                // children of the window. Include them, but prefer visible hits.
                function visual(item) {
                    if (item.objectName === name && item.visible) return item;
                    for (const child of item.children || []) {
                        if (!child.visible) continue;
                        const found = visual(child); if (found) return found;
                    }
                    return null;
                }
                const found = visual(shell.contentItem) || findChild(shell, name);
                verify(!!found, "Missing control: " + name); return found;
            }
            function click(name) {
                const target = obj(name), flick = obj("settingsContentFlick");
                verify(target.visible && target.enabled, "Unavailable control: " + name);
                if (!shell.modalOpen) {
                    for (let i = 0; i < 10; ++i) {
                        const y = target.mapToItem(flick, target.width / 2, target.height / 2).y;
                        if (y >= 5 && y < flick.height - 5) break;
                        mouseWheel(flick, flick.width - 10, flick.height / 2, 0, y < 5 ? 120 : -120);
                        wait(140);
                    }
                    const y = target.mapToItem(flick, target.width / 2, target.height / 2).y;
                    verify(y >= 0 && y <= flick.height, "Could not reveal " + name);
                }
                mouseClick(target, target.width / 2, target.height / 2);
                wait(45);
            }
            function typeText(text) { for (const ch of text) keyClick(ch); }
            function untilPad(name, button, limit) {
                for (let i = 0; focusName() !== name && i < limit; ++i) pad(button);
                focused(name);
            }
            function reviewInstall(id, cancelFirst) {
                const prompt = obj("pluginReview");
                for (let attempt = 0; attempt < (cancelFirst ? 2 : 1); ++attempt) {
                    pad("south");
                    tryCompare(prompt, "opened", true);
                    verify(prompt.contentItem.contentChildren[0].text.includes(id));
                    verify(!manager.busy);
                    tryCompare(prompt.standardButton(Controls.Dialog.Cancel), "activeFocus", true);
                    if (cancelFirst && attempt === 0) {
                        pad("east");
                        tryCompare(prompt, "visible", false);
                        focused("pluginInstall_" + id);
                        verify(!record(manager.installed, id));
                        verify(!manager.busy);
                        continue;
                    }
                    pad("right");
                    tryCompare(prompt.standardButton(Controls.Dialog.Ok), "activeFocus", true);
                    pad("south");
                    tryCompare(prompt, "visible", false);
                }
            }
            function outcome(action, ok) {
                tryCompare(manager, "action", action, 6000);
                tryCompare(manager, "busy", false, 10000);
                compare(manager.ok, ok, action + ": " + manager.code + " " + manager.message);
            }
            function record(list, id) { return list.find(row => row.id === id); }
            function editScreen(screen) {
                const editor = obj("pluginEditors");
                tryCompare(editor, "opened", true); tryCompare(editor, "screen", screen);
                return editor;
            }
            function test_lifecycle() {
                live.targetWindow(shell); shell.requestActivate();
                tryCompare(shell, "active", true); compare(shell.route, "pcs");
                size(1440,900);
                keyboard(Qt.Key_PageDown); tryCompare(shell, "route", "settings");
                const category = shell.categories.indexOf("Plugins");
                for (let i=0; i<category; ++i) keyboard(Qt.Key_Down);
                compare(shell.category, category); keyboard(Qt.Key_Right);
                const page = obj("pluginSettings");
                tryCompare(manager, "loaded", true, 6000); compare(manager.installed.length, 0);
                compare(page.tab, "installed"); focused("pluginTabInstalled");
                shot("01-empty-library");
                click("pluginTabCore"); tryCompare(page, "tab", "core");
                for (const p of manager.providers) {
                    verify(!!p.version);
                    const label = obj("corePlugin_" + p.id);
                    verify(label.visible && label.text.includes("Version " + p.version));
                }
                shot("01-core-versions");
                click("pluginTabInstalled");
                click("pluginBrowseAvailable"); tryCompare(page, "tab", "available");
                verify(record(manager.available, southpaw).compatible === false); // Linux platform
                verify(!obj("pluginInstall_" + southpaw).enabled);
                shot("02-available-catalog");
                click("pluginRow_" + shadow); editScreen("details");
                shot("03-plugin-details"); keyboard(Qt.Key_Escape);
                focused("pluginRow_" + shadow);

                // The ordinary install → enable → configure → disable path is
                // reachable through SDL alone, including confirmation and Back.
                size(960,540); verify(live.connectPad(), "Cannot attach SDL gamepad");
                // Density is intentionally chosen once on settings entry. Cycle
                // with the pad so this is the actual handheld layout/legend, not
                // the desktop form with a controller merely plugged in later.
                pad("r"); tryCompare(shell, "route", "pcs");
                pad("r"); tryCompare(shell, "route", "settings");
                compare(shell.category, category); pad("right");
                untilPad("pluginRow_" + shadow,"down",6);
                pad("right"); focused("pluginChannel_" + shadow);
                pad("right"); focused("pluginInstall_" + shadow);
                verify(obj("footerBack").visible);
                shot("04-handheld-controller");
                reviewInstall(shadow, true); outcome("install", true);
                compare(record(manager.installed, shadow).enabled, false);
                const rail = obj("settingsCategoryList");
                focused("pluginViewInstalled"); pad("south");
                tryCompare(page, "tab", "installed"); focused("pluginRow_" + shadow);
                pad("right"); focused("pluginChannel_" + shadow);
                pad("right"); focused("pluginToggle_" + shadow);
                pad("south"); outcome("enable", true); verify(record(manager.installed, shadow).enabled);
                focused("pluginToggle_" + shadow);
                pad("right"); focused("pluginConfig_" + shadow); pad("south");
                editScreen("config"); focused("pluginStrength");
                const original = record(manager.installed, shadow).config.strength;
                pad("left"); pad("east"); focused("pluginConfig_" + shadow);
                compare(record(manager.installed, shadow).config.strength, original);
                pad("south"); editScreen("config"); focused("pluginStrength");
                pad("right"); pad("right"); compare(shell.activeFocusItem.value, original + 2);
                size(1280,800); shot("05-plugin-configuration");
                pad("down"); focused("pluginSave"); pad("south"); outcome("save-settings",true);
                compare(record(manager.installed, shadow).config.strength, original + 2);
                focused("pluginConfig_" + shadow); wait(120); pad("left"); focused("pluginToggle_" + shadow);
                pad("south"); outcome("disable",true);
                verify(!record(manager.installed, shadow).enabled);
                compare(record(manager.installed, shadow).config.strength, original + 2);
                shot("06-disabled-plugin");

                click("pluginTabRepositories"); click("pluginAddRepository");
                editScreen("address"); focused("repoAddress");
                pad("south"); tryCompare(obj("consoleKeyboard"), "opened", true);
                pad("east"); focused("repoAddress");
                keyboard(Qt.Key_Return); verify(obj("pluginEditorFeedback").text.length > 0);
                typeText(repositoryUrl); compare(obj("repoAddress").text, repositoryUrl);
                keyboard(Qt.Key_Return); outcome("preview",true);
                const editor = editScreen("trust"), address = editor.review.address;
                verify(address.startsWith(repositoryUrl)); compare(manager.repositories.length,1);
                shot("07-source-review"); click("repoTrust"); outcome("trust",true);
                compare(manager.repositories.length,2);
                shot("08-repositories");

                click("pluginTabAvailable"); click("pluginSearch");
                typeText("Dusk"); compare(obj("pluginSearch").text,"Dusk");
                // Verification errors: a real signature mismatch, generated by
                // the publisher, verified by the child and rendered at the row.
                verify(live.fixture("bad-signature",true)); verify(live.fixture("delay",true));
                pad("down"); focused("pluginRow_" + dusk);
                pad("right"); focused("pluginChannel_" + dusk);
                pad("south"); outcome("channel", true);
                compare(record(manager.available, dusk).channel, "pre-release");
                compare(record(manager.installed, shadow).channel, "stable");
                focused("pluginChannel_" + dusk);
                pad("right"); focused("pluginInstall_" + dusk);
                reviewInstall(dusk, false); tryCompare(manager,"phase","downloading");
                verify(manager.busy); shot("09-installing", 50); verify(manager.busy);
                outcome("install",false); compare(manager.code,"bad_signature");
                verify(!record(manager.installed,dusk));
                verify(obj("pluginFeedback_" + dusk).text.includes(manager.message));
                focused("pluginInstall_" + dusk);
                shot("10-verification-failed");
                verify(live.fixture("bad-signature",false)); verify(live.fixture("delay",false));
                reviewInstall(dusk, false); outcome("install",true);
                compare(record(manager.installed,dusk).version,"1.0.0");
                compare(record(manager.installed, dusk).channel, "pre-release");
                shot("11-install-success");
                click("pluginTabInstalled"); compare(manager.installed.length,2);
                click("pluginToggle_" + dusk); outcome("enable",true);
                shot("12-installed-library");
                click("pluginTabRepositories"); verify(live.fixture("current",true));
                click("pluginRefresh_" + address); outcome("refresh",true);
                verify(record(manager.installed,dusk).updateAvailable);
                click("pluginTabInstalled");
                live.disconnectPad(); size(1440,900);
                shot("13-update-available");
                verify(live.fixture("bad-signature",true));
                click("pluginUpdate_" + dusk); outcome("update",false);
                compare(manager.code,"bad_signature");
                compare(record(manager.installed,dusk).version,"1.0.0");
                verify(record(manager.installed,dusk).enabled);
                verify(live.fixture("bad-signature",false));
                click("pluginUpdate_" + dusk); outcome("update",true);
                compare(record(manager.installed,dusk).version,"1.1.0");
                verify(!record(manager.installed,dusk).updateAvailable);
                click("pluginRow_" + dusk); editScreen("details"); click("pluginUninstall");
                editScreen("remove"); click("pluginRemove"); outcome("uninstall",true);
                verify(!record(manager.installed,dusk)); verify(!!record(manager.installed,shadow));
                // Details has its own install entry point. Reject a bad package
                // there, then retry with Enter; only a valid install may close it.
                click("pluginTabAvailable"); click("pluginRow_" + dusk); editScreen("details");
                focused("pluginInstall"); verify(live.fixture("bad-signature",true));
                keyboard(Qt.Key_Return); outcome("install",false); compare(manager.code,"bad_signature");
                editScreen("details"); verify(!record(manager.installed,dusk)); focused("pluginInstall");
                verify(live.fixture("bad-signature",false)); keyboard(Qt.Key_Return); outcome("install",true);
                compare(record(manager.installed,dusk).version,"1.1.0"); focused("pluginViewInstalled");
                keyboard(Qt.Key_Return); tryCompare(page,"tab","installed"); focused("pluginRow_" + dusk);
                keyboard(Qt.Key_Return); editScreen("details"); click("pluginUninstall");
                editScreen("remove"); click("pluginRemove"); outcome("uninstall",true);
                verify(!record(manager.installed,dusk));
                click("pluginTabRepositories"); click("pluginRepo_" + address);
                editScreen("repository"); click("repoRemove"); editScreen("removeRepository");
                click("pluginRemove"); outcome("remove-repo",true); compare(manager.repositories.length,1);
                // The child may finish before the closed dialog has returned focus.
                tryCompare(shell,"modalOpen",false); focused("pluginAddRepository");
                keyboard(Qt.Key_Escape); tryCompare(rail.currentItem,"activeFocus",true);
                const diag = shell.categories.indexOf("Diagnostics"); verify(diag >= 0);
                for (let i=category; i>diag; --i) keyboard(Qt.Key_Up);
                compare(shell.category,diag); keyboard(Qt.Key_Right);
                untilKeyboardDisclosure();
                keyboard(Qt.Key_Return); tryCompare(obj("providerInventory"),"visible",true);
                verify(manager.providers.length > 0); shot("14-advanced-diagnostics");
            }
            function untilKeyboardDisclosure() {
                for (let i=0; i<8 && focusName() !== "providerDisclosure"; ++i) keyboard(Qt.Key_Down);
                focused("providerDisclosure");
            }
        }
    }
}
