import QtQuick
import Streaming.Ui 1.0 as Ui
import QtQuick.Controls 2.5
import QtQuick.Window 2.2
import "ConsoleStyle.js" as Style

Ui.Slider {
    theme: TsukiTheme
    padding: 6
    id: control
    property var settingsRowHost: null
    readonly property bool desktop: !!settingsRowHost && settingsRowHost.desktop === true
    property string valueText: qsTr("%1 Mbps").arg(value / 1000)
    signal settingsCommitted(real newValue)
    function openSettingsEditor(row) { row.settingsNavigation.openValueEditor(row, control, true) }
    Keys.onPressed: function(event) { event.accepted = settingsRowHost && settingsRowHost.settingsNavigation ? settingsRowHost.settingsNavigation.handleRowKey(settingsRowHost, event) : false }
    implicitHeight: desktop ? 44 : Style.px(48, Window.window)
    Binding { target: control; property: "topPadding"; when: control.desktop; value: 20 }
    background.visible: desktop || !settingsRowHost
    handle.visible: desktop || !settingsRowHost
    ConsoleText { anchors.fill: parent; font.pixelSize: control.desktop ? 14 : Style.typeSize("body", control.Window.window); visible: !!control.settingsRowHost; text: control.valueText; horizontalAlignment: Text.AlignRight; verticalAlignment: control.desktop ? Text.AlignTop : Text.AlignVCenter }
    MouseArea { anchors.fill: parent; visible: !!control.settingsRowHost && !control.desktop; onClicked: control.openSettingsEditor(control.settingsRowHost) }
}
