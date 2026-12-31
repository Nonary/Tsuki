import "ConsoleStyle.js" as Style
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: root
    property var settingsNavigation: null
    property bool restrictedScene: false
    spacing: Style.px(16, Window.window)
    required property var updates
    readonly property var rows: [manageUpdates, setup, community, check, ...(available ? [dismiss] : []), ...modules.rows, quit]
    readonly property string moduleNotice: modules.notice || (available && !restrictedScene
        ? qsTr("Tsuki %1 is available in Settings → About.").arg(updates.pendingVersion) : "")
    signal quitRequested()
    property string browserNote: ""
    readonly property bool available: updates.stateName === "Available"
    readonly property bool checking: updates.stateName === "Checking"

    RowLayout {
        Layout.topMargin: Style.px(12, root.Window.window)
        Layout.leftMargin: Style.px(16, root.Window.window)
        spacing: Style.px(18, root.Window.window)
        LauncherMark { size: Style.px(48, root.Window.window) }
        Column {
            ConsoleText {
                text: qsTr("About Tsuki")
                font.family: TsukiTheme.displayFace; font.pixelSize: Style.typePx(38, root.Window.window)
            }
            ConsoleText { role: "secondary"; text: qsTr("Version %1").arg(root.updates.version) }
        }
    }
    SettingsAction {
        settingsNavigation: root.settingsNavigation
        id: setup
        visible: !root.restrictedScene
        text: qsTr("Setup guide")
        Layout.fillWidth: true
        onClicked: root.browserNote = root.updates.openSetupGuide() ? "" : qsTr("Could not open the browser.")
    }
    SettingsAction {
        settingsNavigation: root.settingsNavigation
        id: community
        visible: !root.restrictedScene
        text: qsTr("Community")
        Layout.fillWidth: true
        onClicked: root.browserNote = root.updates.openCommunity() ? "" : qsTr("Could not open the browser.")
    }
    SettingsAction {
        settingsNavigation: root.settingsNavigation
        id: check
        visible: !root.restrictedScene
        objectName: "launcherUpdate"
        text: root.available ? qsTr("Download update %1").arg(root.updates.pendingVersion)
                             : root.checking ? qsTr("Checking for updates…") : qsTr("Check for updates")
        Layout.fillWidth: true
        onClicked: {
            if (root.checking)
                return;
            root.browserNote = "";
            if (root.available)
                root.browserNote = root.updates.openDownload() ? qsTr("Sent the release page to your browser. No update was installed.") : qsTr("Could not open the browser.");
            else
                root.updates.check();
        }
    }
    SettingsAction {
        settingsNavigation: root.settingsNavigation
        id: dismiss
        objectName: "launcherDismissUpdate"
        visible: root.available && !root.restrictedScene
        text: qsTr("Dismiss update")
        Layout.fillWidth: true
        onClicked: {
            check.forceActiveFocus();
            root.browserNote = "";
            root.updates.dismiss();
        }
    }
    ConsoleText {
        Layout.fillWidth: true
        visible: !!text
        wrapMode: Text.Wrap
        role: "secondary"
        text: {
            if (root.browserNote)
                return root.browserNote;
            switch (root.updates.stateName) {
            case "Current": return qsTr("No newer compatible update was found.");
            case "Failed": return qsTr("Could not check for updates. Try again later.");
            case "Unconfigured": return qsTr("This build has no configured update source.");
            case "Dismissed": return qsTr("The available update was dismissed.");
            default: return "";
            }
        }
    }
    ConsoleText {
        Layout.fillWidth: true
        visible: typeof coreUpdater === "undefined"
        wrapMode: Text.Wrap
        text: qsTr("Press F10 to open the built-in launcher for module updates, rollback and diagnostics exports.")
    }
    SettingsAction {
        id: manageUpdates
        objectName: "manageUpdates"
        settingsNavigation: root.settingsNavigation
        visible: root.restrictedScene && typeof backend.plugins.openBuiltIn === "function"
        Layout.fillWidth: true
        text: qsTr("Manage Tsuki and module updates…")
        onClicked: backend.plugins.openBuiltIn(false)
    }
    CoreUpdateSettings {
        id: modules
        Layout.fillWidth: true
        settingsNavigation: root.settingsNavigation
        updater: typeof coreUpdater === "undefined" ? null : coreUpdater
        visible: !!updater
    }
    SettingsAction {
        settingsNavigation: root.settingsNavigation
        id: quit
        Layout.fillWidth: true
        text: qsTr("Quit Tsuki…")
        onClicked: root.quitRequested()
    }
}
