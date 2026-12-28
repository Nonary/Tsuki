import QtQuick
import QtTest
import ".."

Item {
    QtObject {
        id: preferences
        property string displayMode: "maximized"
        property bool controllerFullscreen: true
    }
    Window { id: launcher; visible: true; width: 300; height: 200 }
    LauncherWindowMode { id: policy; window: launcher; preferences: preferences }
    Item { id: firstPage }
    Item { id: secondPage }
    LauncherPageFade { id: fade; ready: true }
    Component {
        id: recoveryWindow
        LauncherRecovery {
            launcherPreferences: QtObject {
                readonly property bool activeCoreSandbox: true
                property bool sandboxCorePlugins: true
            }
        }
    }
    TestCase {
        name: "LauncherWindow"
        when: windowShown
        function test_display_policy() {
            policy.start();
            tryCompare(launcher, "visibility", Window.Maximized);
            policy.suspended = true;
            policy.controllerConnected();
            compare(launcher.visibility, Window.Maximized);
            policy.suspended = false;
            policy.resume();
            tryCompare(launcher, "visibility", Window.FullScreen);
            preferences.controllerFullscreen = false;
            tryCompare(launcher, "visibility", Window.Maximized);
            preferences.controllerFullscreen = true;
            tryCompare(launcher, "visibility", Window.FullScreen);
            policy.toggle();
            tryCompare(launcher, "visibility", Window.Maximized);
            compare(preferences.displayMode, "maximized");
            policy.choose("fullscreen");
            tryCompare(launcher, "visibility", Window.FullScreen);
            compare(preferences.displayMode, "fullscreen");
            policy.choose("windowed");
            tryCompare(launcher, "visibility", Window.Windowed);
            compare(preferences.displayMode, "windowed");
        }
        function test_worker_controls_display_policy() {
            policy.ready = false;
            policy.controllerSeen = false;
            policy.override = -1;
            preferences.displayMode = "maximized";
            preferences.controllerFullscreen = true;
            // Different automatic choices verify that the renderer consults
            // the supplied table without changing the saved preference.
            policy.modes = [0, 0, 2, 2, 1, 2, 0, 1, 0, 0, 1, 0, 2, 2, 2, 2, 2, 2];
            policy.start();
            tryCompare(launcher, "visibility", Window.Windowed);
            policy.controllerConnected();
            tryCompare(launcher, "visibility", Window.Maximized);
            policy.toggle();
            tryCompare(launcher, "visibility", Window.FullScreen);
            compare(preferences.displayMode, "maximized");
            policy.modes = null;
        }
        function test_reduce_motion() {
            fade.activePage = firstPage;
            verify(fade.running);
            fade.activePage = secondPage;
            compare(firstPage.opacity, 1);
            verify(fade.running);
            fade.reducedMotion = true;
            compare(fade.running, false);
            compare(secondPage.opacity, 1);
            fade.activePage = firstPage;
            compare(fade.running, false);
            compare(firstPage.opacity, 1);
        }
        function test_recovery_needs_no_launcher_or_backend() {
            const recovery = createTemporaryObject(recoveryWindow, null);
            verify(recovery);
            const toggle = findChild(recovery, "sandboxCorePluginsToggle");
            verify(toggle.checked);
            mouseClick(toggle);
            compare(recovery.launcherPreferences.sandboxCorePlugins, false);
            compare(recovery.launcherPreferences.activeCoreSandbox, true);
            mouseClick(toggle);
            compare(recovery.launcherPreferences.sandboxCorePlugins, true);
            recovery.close();
        }
    }
}
