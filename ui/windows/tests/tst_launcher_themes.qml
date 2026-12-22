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
        compare(app.color.toString(), "#0b0d10")
        verify(!findChild(app, "launcherTheme"))
    }
}
