import QtQuick
import QtTest

// Run by scripts/test-plugin-library.sh. Each case gets a fresh process
// and an actual packaged UI. Only the disposable profile survives a switch.
TestCase {
    name: "LauncherThemesLive"
    when: windowShown
    property var shell
    readonly property var manager: backend.plugins

    function init() {
        const scene = Qt.createComponent("qrc:/Main.qml")
        compare(scene.status, Component.Ready, scene.errorString())
        shell = createTemporaryObject(scene, null, {launcherPreferences: prefs, launcherUpdates: releaseCheck})
        verify(!!shell)
        live.targetWindow(shell)
        tryCompare(shell, "visible", true)
        shell.requestActivate()
        tryCompare(shell, "active", true)
        if (prefs.uiProviderId === "core.launcher-ui") return
        tryCompare(manager, "loaded", true, 6000)
        verify(manager.ok, manager.message)
    }
    function cleanup() {
        live.disconnectPad()
        live.targetWindow(null)
    }
    function saved(name) {
        tryCompare(manager, "action", "save-settings")
        tryCompare(manager, "busy", false, 6000)
        verify(manager.ok, manager.message)
        const page = manager.settingsPages.find(p => p.id === prefs.uiProviderId)
        compare(page.config.theme, name)
        compare(page.overridden.length, name === "Night" ? 0 : 1)
    }
    function pad(button) {
        verify(live.pressPad(button), button)
        wait(40)
    }
    function test_tsuki() {
        compare(prefs.uiProviderId, "core.launcher-ui")
        compare(shell.color.toString(), "#0b0d10")
        shell.width = 960
        shell.height = 540
        verify(live.connectPad())
        pad("r")
        tryCompare(shell, "route", "settings")
        const category = shell.categories.indexOf("Interface")
        for (let i = 0; i < category; ++i) pad("down")
        compare(shell.category, category)
        pad("right")
        verify(!findChild(shell, "launcherTheme"))
    }
    function test_gallery() {
        compare(prefs.uiProviderId, "core.launcher-ui.gallery")
        const picker = findChild(shell, "themePicker")
        compare(shell.light, false)
        mouseClick(picker, picker.width * 0.75, picker.height / 2)
        saved("Print")
        compare(shell.light, true)
        compare(picker.currentIndex, 1)
        verify(shell.activeFocusItem && shell.activeFocusItem.text === "Print",
               "The selected gallery control retains focus after saving")
    }
    function test_gallery_restart() {
        compare(shell.light, true)
        compare(findChild(shell, "themePicker").currentIndex, 1)
    }
}
