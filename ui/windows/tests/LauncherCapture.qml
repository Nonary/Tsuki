import QtQuick
import QtTest
import ".."

// Staged as tst_capture.qml by scripts/capture-launcher.sh; normal test runs
// never write PNGs. The window, layout, and delegates are the production ones.
LauncherMocks {
    Main {
        id: launcher
        launcherPreferences: prefs
        launcherUpdates: releaseCheck

        TestCase {
            name: "LauncherCapture"
            when: windowShown
            function verifyLibrarySubtitle(image) {
                const label = findChild(launcher, "selectedGameContext");
                if (!label) return; // The historical launcher had no subtitle.
                compare(label.text, "Studio PC");
                const pos = label.mapToItem(launcher.contentItem, 0, 0);
                // The fixture poster is dark here. Check for light glyph pixels,
                // not an exact raster/font hash: a visible Label can still be
                // occluded by the shader backdrop in the actual OpenGL frame.
                let ink = 0;
                const right = Math.min(image.width, Math.floor(pos.x + label.contentWidth));
                const bottom = Math.min(image.height, Math.floor(pos.y + label.height));
                for (let y = Math.max(0, Math.ceil(pos.y)); y < bottom && ink < 12; ++y) {
                    for (let x = Math.max(0, Math.ceil(pos.x)); x < right; ++x) {
                        const r = image.red(x, y), g = image.green(x, y), b = image.blue(x, y);
                        if (Math.min(r, g, b) > 125) ++ink;
                    }
                }
                verify(ink >= 12, "Library host subtitle must be visible above the backdrop");
            }
            function shot(name) {
                waitForPolish(launcher.contentItem);
                // Allow page and focus transitions and local async image loads to settle.
                wait(400);
                const image = grabImage(launcher.contentItem);
                compare(image.width, launcher.width);
                compare(image.height, launcher.height);
                if (name === "library") verifyLibrarySubtitle(image);
                image.save(name + ".png");
            }
            function game(id, name, art) {
                return {appid: id, name, boxart: art ? Qt.resolvedUrl("covers/" + art + ".svg").toString() : "",
                        running: false, hidden: false};
            }
            function test_capture() {
                launcher.requestActivate();
                tryCompare(launcher, "active", true);
                compare(launcher.width, 1280);
                compare(launcher.height, 720);
                compare(launcher.route, "pcs");
                console.info("Capture scene graph:", launcher.contentItem.GraphicsInfo.api === GraphicsInfo.OpenGL ? "OpenGL" : launcher.contentItem.GraphicsInfo.api);
                compare(LauncherNavigation.inputMethod, "keyboard");
                shot("pcs-empty");
                if (findChild(launcher, "addressField")) {
                    keyClick(Qt.Key_Return);
                    tryCompare(findChild(launcher, "addressField"), "activeFocus", true);
                    shot("add-pc");
                    keyClick(Qt.Key_Escape);
                    tryCompare(launcher, "modalOpen", false);
                }

                launcher.markPhysicalInput("mouse");
                compare(LauncherNavigation.pointer, true);
                const host = "192.0.2.10";
                discovery.candidate(host, "Studio PC");
                discovery.candidate("192.0.2.20", "Living Room");
                discovery.candidate("192.0.2.30", "Workshop");
                backend.availability(host, "paired", backend.libraryIdentity());
                backend.availability("192.0.2.20", "candidate", "");
                backend.availability("192.0.2.30", "unavailable", "");
                launcher.selectHost(host);
                launcher.focusPage();
                compare(launcher.pcStatus, "paired");
                shot("pcs-populated");

                launcher.browse(host);
                backend.recentlyPlayed = ["1", "3"];
                const games = [game("1", "Orbit Relay", "orbit-relay"), game("2", "Driftline", "driftline"),
                               game("3", "Night Signal", "night-signal"), game("4", "Desktop", ""),
                               game("5", "Steam Big Picture", "")];
                backend.snapshot("Studio PC", games, "1");
                backend.done(true);
                compare(launcher.route, "library");
                tryCompare(findChild(launcher, "allGamesShelf"), "count", games.length);
                shot("library");

                launcher.navigate("settings");
                compare(launcher.route, "settings");
                compare(launcher.category, 0);
                shot("settings-video");
                launcher.category = 4;
                shot("settings-interface");
                launcher.category = 0;

                // The original launcher only tracked the input method; the newer
                // desktop/console policy also tracks whether a pad is attached.
                prefs.controllerFullscreen = false; // Keep the requested viewport when the pad connects.
                if ("gamepadConnected" in launcher)
                    launcher.gamepadConnected = true;
                LauncherNavigation.padAction("xbox", "right", false);
                launcher.width = 960;
                launcher.height = 540;
                launcher.navigate("pcs");
                compare(launcher.route, "pcs");
                tryCompare(launcher, "width", 960);
                tryCompare(launcher, "height", 540);
                compare(LauncherNavigation.inputMethod, "controller");
                if ("desktopPreferences" in launcher)
                    compare(launcher.desktopPreferences, false);
                shot("pcs-handheld");
                if (findChild(launcher, "libraryPlay")) {
                    launcher.navigate("home");
                    tryCompare(launcher, "route", "library");
                    shot("library-handheld");
                    launcher.navigate("settings");
                    shot("settings-handheld");
                }
            }
        }
    }
}
