import QtQuick
import QtQuick.Layouts
import "ConsoleStyle.js" as Style

// A list action, not a second toolbar: align captions with the other settings.
ConsoleButton {
    id: action
    Layout.fillWidth: true
    textOnly: true
    textAlignment: Text.AlignLeft
    Accessible.description: settingsHelp
    readonly property bool desktop: !!settingsNavigation && settingsNavigation.desktopPreferences === true
    readonly property Item desktopHelpLink: hint.helpButton
    implicitHeight: Math.max(desktop ? 48 : Style.px(48, Window.window), contentItem.implicitHeight + topPadding + bottomPadding)
    font.pixelSize: desktop ? 16 : Style.typeSize("body", Window.window)
    background: RowWash { focused: action.focusVisible; hovered: action.enabled && action.hovered }
    topPadding: desktop ? 8 : 0
    bottomPadding: topPadding + (hint.visible ? hint.height + 4 : 0)
    DesktopSettingHint {
        id: hint
        row: action
        visible: action.desktop && (!!fullText || unavailable)
        x: action.leftPadding; width: action.availableWidth
        y: action.height - action.bottomPadding + 4; height: implicitHeight
    }
}
