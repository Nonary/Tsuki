import QtQuick
import QtQuick.Controls
import "ConsoleStyle.js" as Style

AbstractButton {
    id: button
    required property bool fullscreen
    implicitHeight: Style.px(52, Window.window)
    implicitWidth: implicitHeight
    padding: Style.px(13, Window.window)
    hoverEnabled: true
    activeFocusOnTab: true
    text: fullscreen ? qsTr("Exit fullscreen") : qsTr("Fullscreen")
    Accessible.name: text
    ToolTip.text: text + " (F11)"
    ToolTip.visible: hovered || (activeFocus && !LauncherNavigation.pointer)
    ToolTip.delay: 400
    readonly property bool marked: hovered || down || (activeFocus && !LauncherNavigation.pointer)
    background: BrushStroke {
        visible: button.marked
        gold: button.activeFocus && !LauncherNavigation.pointer
        focused: button.activeFocus
    }
    contentItem: Item {
        Repeater {
            model: 4
            delegate: Item {
                id: corner
                required property int index
                width: parent.width * 0.38; height: width
                x: index % 2 === 0 ? 0 : parent.width - width
                y: index < 2 ? 0 : parent.height - height
                rotation: [0, 90, 270, 180][index] + (button.fullscreen ? 180 : 0)
                Rectangle { width: parent.width; height: Math.max(2, width * 0.23); color: button.activeFocus && !LauncherNavigation.pointer ? TsukiTheme.accentText : button.marked ? TsukiTheme.accent : TsukiTheme.muted }
                Rectangle { height: parent.height; width: Math.max(2, height * 0.23); color: button.activeFocus && !LauncherNavigation.pointer ? TsukiTheme.accentText : button.marked ? TsukiTheme.accent : TsukiTheme.muted }
            }
        }
    }
    Keys.onReturnPressed: clicked()
    Keys.onEnterPressed: clicked()
}
