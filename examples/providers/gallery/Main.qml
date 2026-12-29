pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Streaming.Ui 1.0 as Ui

Window {
    id: app
    // The launcher sets these properties. Plain qml also works with no backend.
    property var cliRequest
    property var launcherPreferences
    property var launcherUpdates
    property bool sessionOwnsInput: false
    property bool gamepadConnected: false
    readonly property var sections: ["Controls", "Text & input", "Navigation", "Feedback", "Library", "Telemetry", "Plugin settings"]
    property int section: 0
    property bool light: preference.current === "Print"
    Ui.ThemePreference {
        id: preference
        // Optional context property supplied by the native launcher.
        manager: typeof backend === "undefined" ? null : backend.plugins // qmllint disable unqualified
        providerId: app.launcherPreferences ? app.launcherPreferences.uiProviderId : ""
        onFailed: message => notification.show(message)
        Component.onCompleted: load()
    }
    readonly property bool compact: width < 940 || height < 605
    readonly property Ui.Theme skin: light ? printTheme : night
    readonly property url assets: Qt.resolvedUrl("../../../ui/windows/")
    width: 1160; height: 820
    minimumWidth: 360; minimumHeight: 380
    visible: true
    title: "Moonlight UI · Element gallery"
    color: skin.canvas

    function markPhysicalInput(method) {}
    function routePadButton(family, button) {
        const picker = activeFocusItem as Ui.ComboBox
        if (button === "l" || button === "r") {
            if (feedback.confirming || (picker && picker.popup.visible)) return 0
            section = (section + sections.length + (button === "l" ? -1 : 1)) % sections.length
            return 0
        }
        if (picker && picker.popup.visible && (button === "up" || button === "down"))
            return button === "up" ? Qt.Key_Up : Qt.Key_Down
        return ({south: Qt.Key_Return, east: Qt.Key_Escape, up: Qt.Key_Backtab, down: Qt.Key_Tab,
                 left: Qt.Key_Left, right: Qt.Key_Right})[button] || 0
    }
    function smokeShelf() {
        return pages.count === sections.length && !!settingsPreview.firstControl &&
               inter.status === FontLoader.Ready && library.coversReady
    }
    onActiveFocusItemChanged: {
        const item = activeFocusItem
        for (let p = item; p; p = p.parent) {
            if (p instanceof Page) { (p as Page).reveal(item); break }
        }
    }

    FontLoader { id: inter; source: app.assets + "assets/Inter.ttf" }
    Ui.Theme { id: night; face: inter.name; reducedMotion: motion.checked }
    PrintTheme { id: printTheme; face: inter.name; reducedMotion: motion.checked }
    Ui.Toast { id: notification; objectName: "toast"; theme: app.skin; parent: app.contentItem }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: app.compact ? 68 : 78
            color: app.skin.surface
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: app.compact ? 16 : 26
                anchors.rightMargin: anchors.leftMargin
                spacing: 12
                Item {
                    implicitWidth: 34; implicitHeight: 34
                    Rectangle {
                        anchors.fill: parent; radius: width / 2
                        color: app.skin.accent
                        Rectangle { x: 11; y: -2; width: 26; height: 26; radius: 13; color: app.skin.surface }
                        Rectangle { x: 23; y: 3; width: 8; height: 8; rotation: 45; color: app.skin.focus }
                    }
                }
                Ui.Label {
                    theme: app.skin
                    text: app.width < 540 ? "UI" : "Element gallery"
                    font.pixelSize: 21; font.weight: Font.Bold
                    Layout.fillWidth: true
                }
                Ui.Label {
                    visible: app.width >= 680
                    theme: app.skin
                    text: "Theme"
                    role: "caption"
                }
                Ui.Segments {
                    objectName: "themePicker"
                    theme: app.skin
                    choices: preference.available ? preference.choices : ["Night", "Print"]
                    enabled: !preference.providerId || preference.available
                    id: themes
                    Binding { target: themes; property: "currentIndex"; value: themes.savedIndex() }
                    function savedIndex() { return choices.indexOf(app.light ? "Print" : "Night") }
                    onActivated: index => {
                        if (preference.providerId) preference.select(choices[index])
                        else app.light = choices[index] === "Print"
                        currentIndex = savedIndex()
                    }
                    Layout.preferredWidth: app.compact ? 166 : 196
                    Layout.fillWidth: false
                }
            }
        }
        Ui.Divider { theme: app.skin; Layout.fillWidth: true }
        Ui.Choice {
            visible: app.compact
            theme: app.skin
            choices: app.sections
            Binding { target: currentPage; property: "currentIndex"; value: app.section }
            id: currentPage
            objectName: "currentPage"
            onActivated: index => app.section = index
            Layout.fillWidth: true
            Layout.topMargin: 12
            Layout.leftMargin: 16; Layout.rightMargin: 16
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0
            Rectangle {
                visible: !app.compact
                color: app.skin.surface
                Layout.preferredWidth: 238
                Layout.fillHeight: true
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 6
                    Ui.Label {
                        theme: app.skin
                        text: "MOONLIGHT.UI   /   1.0"
                        font.pixelSize: 12
                        font.weight: Font.Bold
                        font.letterSpacing: 1.4
                        color: theme.muted
                        Layout.margins: 12
                    }
                    Repeater {
                        model: app.sections
                        delegate: Ui.NavItem {
                            required property int index
                            required property string modelData
                            objectName: "section" + index
                            theme: app.skin
                            Layout.fillWidth: true
                            text: modelData
                            prefix: "0" + (index + 1)
                            selected: app.section === index
                            onClicked: app.section = index
                        }
                    }
                    Item { Layout.fillHeight: true }
                    Ui.Switch { id: motion; theme: app.skin; text: "Reduce motion" }
                    Ui.Divider { theme: app.skin; Layout.fillWidth: true }
                    Ui.KeyHint { theme: app.skin; keyLabel: "Tab"; text: "Move focus"; actionable: false }
                }
            }
            Ui.Divider { theme: app.skin; vertical: true; visible: !app.compact; Layout.fillHeight: true }
            StackLayout {
                id: pages
                currentIndex: app.section
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumWidth: 0
                Layout.minimumHeight: 0
                ControlsPage { theme: app.skin; onNotify: message => notification.show(message) }
                FieldsPage { theme: app.skin }
                NavigationPage { theme: app.skin }
                FeedbackPage { id: feedback; theme: app.skin; onBrowse: app.section = 4; onNotify: message => notification.show(message) }
                LibraryPage { id: library; theme: app.skin; covers: app.assets + "tests/covers/" }
                TelemetryPage { theme: app.skin }
                SettingsPage { id: settingsPreview; theme: app.skin; onNotify: message => notification.show(message) }
            }
        }
    }
}
