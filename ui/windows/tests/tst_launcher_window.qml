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
    }
}
