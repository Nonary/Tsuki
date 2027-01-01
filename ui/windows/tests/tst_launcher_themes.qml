import QtQuick
import QtTest
import ".."

TestCase {
    name: "LauncherThemes"
    when: windowShown
    Component {
        id: fixture
        LauncherMocks {
            property alias window: app
            uiProviderId: "core.launcher-ui"
            Main { id: app; launcherPreferences: prefs; launcherUpdates: releaseCheck }
        }
    }
    property var services
    readonly property var app: services ? services.window : null
    function test_minimalLauncher() {
        services = createTemporaryObject(fixture, this)
        verify(!!services)
        tryCompare(app, "visible", true)
        compare(app.title, "Tsuki")
        compare(app.color.toString(), "#0b1120")
        verify(!findChild(app, "launcherTheme"))
        verify(app.background instanceof NightBackdrop)
        compare(app.background.subdued, false)
        app.navigate("settings")
        compare(app.background.subdued, true)
        const categories = findChild(app, "settingsCategoryList")
        tryVerify(() => !!categories.currentItem)
        compare(categories.currentItem.background.color, TsukiTheme.selectedCard)
        compare(categories.currentItem.ink, TsukiTheme.selectedInk)
    }
}
