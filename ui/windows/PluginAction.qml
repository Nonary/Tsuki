import QtQuick
import Moonlight.Ui 1.0 as Ui
import QtQuick.Controls

// The brush marks selection. The underline follows keyboard or pad focus.
Ui.Button {
    theme: TsukiTheme
    primary: prominent
    textOnly: tabStyle
    id: control
    required property var page
    property string pluginIdentity: ""
    property string iconName: ""
    property bool prominent: false
    property bool tabStyle: false
    property bool iconOnly: false
    property Item previousInGroup: null
    property Item nextInGroup: null
    property string settingsHelp: ""
    readonly property string settingsLabel: Accessible.name || text
    readonly property bool settingsAction: true
    function activateSetting() { if (enabled) clicked() }
    Accessible.description: settingsHelp
    Ui.ToolTip {
        theme: control.theme
        text: control.text
        visible: control.iconOnly && control.hovered
    }
    implicitWidth: contentItem.implicitWidth + leftPadding + rightPadding
    implicitHeight: page.touchSize
    leftPadding: iconOnly ? 10 : 12
    rightPadding: leftPadding
    topPadding: 2; bottomPadding: 2
    font.family: TsukiTheme.headingFace
    font.pixelSize: page.actionSize + 1
    font.weight: selected || prominent ? Font.DemiBold : Font.Medium
    ink: TsukiTheme.buttonInk(control)
    contentItem: Row {
        spacing: icon.visible && caption.visible ? 6 : 0
        MaterialIcon {
            id: icon
            visible: !!control.iconName
            anchors.verticalCenter: parent.verticalCenter
            width: control.page.iconSize; height: width
            name: control.iconName; color: control.ink
        }
        Text {
            id: caption
            visible: !control.iconOnly
            anchors.verticalCenter: parent.verticalCenter
            text: control.text; font: control.font; color: control.ink
            textFormat: Text.PlainText; renderType: Text.NativeRendering
        }
    }
    Keys.onPressed: event => { event.accepted = page.handleKey(control, event) }
}
