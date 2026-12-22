import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Window 2.2
import "ConsoleStyle.js" as Style

CheckBox {
    id: control
    property var settingsNavigation: null
    readonly property bool desktop: !!settingsNavigation && settingsNavigation.desktopPreferences === true
    readonly property Item desktopHelpLink: checkHint.helpButton
    readonly property string settingsLabel: text
    readonly property string settingsHelp: description
    Accessible.description: settingsHelp
    function activateSetting() { toggle(); toggled(); clicked() }
    Keys.onPressed: function(event) { event.accepted = settingsNavigation ? settingsNavigation.handleRowKey(control, event) : false }
    onActiveFocusChanged: if (activeFocus && settingsNavigation) settingsNavigation.rowFocused(control)
    property string description: ToolTip.text
    implicitHeight: Math.max(desktop ? 48 : Style.px(64, Window.window), labels.implicitHeight + topPadding + bottomPadding)
    leftPadding: Style.px(16, Window.window); rightPadding: indicator.width + Style.px(44, Window.window)
    topPadding: desktop ? 11 : Style.px(16, Window.window); bottomPadding: topPadding
    hoverEnabled: true
    background: RowWash {
        focused: control.activeFocus
        hovered: control.enabled && control.desktop && control.hovered
    }
    indicator: Item {
        x: control.width - width - Style.px(16, control.Window.window); y: (control.height-height)/2
        width: height * 1.88; height: control.desktop ? 26 : Style.px(32, control.Window.window)
        opacity: control.enabled ? 1 : 0.54
        Rectangle {
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            height: Math.round(parent.height * 0.84); width: height
            radius: 4
            color: control.checked ? TsukiTheme.accent : TsukiTheme.field
            border.color: TsukiTheme.line
            Text {
                visible: control.checked
                anchors.centerIn: parent
                color: "black"
                text: "✓"
                font.bold: true
                font.pixelSize: parent.height * 0.78
            }
        }
    }
    contentItem: Item {
        implicitHeight: labels.implicitHeight
        Column {
        id: labels; width: parent.width; anchors.verticalCenter: parent.verticalCenter; spacing: control.desktop ? 4 : Style.px(8, control.Window.window)
        ConsoleText { width: parent.width; font.family: TsukiTheme.headingFace; font.weight: Font.DemiBold; font.pixelSize: control.desktop ? 18 : Style.typeSize("body", control.Window.window); text: control.text; wrapMode: Text.Wrap; color: control.enabled ? TsukiTheme.text : TsukiTheme.disabled }
        DesktopSettingHint {
            id: checkHint
            row: control
            visible: control.desktop && (!!fullText || unavailable)
            width: parent.width
            height: implicitHeight
        }
        ConsoleText { width: Math.min(parent.width, Style.px(560, control.Window.window)); text: control.description; role: "secondary"; wrapMode: Text.Wrap; visible: !control.settingsNavigation && text.length > 0 }
        }
    }
}
