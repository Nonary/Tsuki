import QtQuick
import QtQuick.Controls
import "ConsoleStyle.js" as Style

// Pointer equivalents of the rail's Left / Right controls. Keep the focus
// cursor on the tile, including when an item scrolls into view.
Row {
    id: arrows
    required property ListView view
    required property int lastIndex
    required property int selectedIndex
    required property string section
    signal step(int delta)
    spacing: Style.px(6, Window.window)
    visible: view.contentWidth + view.leftMargin + view.rightMargin > view.width + 1
    Repeater {
        model: 2
        delegate: AbstractButton {
            required property int index
            id: button
            width: Style.px(46, Window.window); height: width
            focusPolicy: Qt.NoFocus
            hoverEnabled: true
            Accessible.name: index ? qsTr("Next in %1").arg(arrows.section) : qsTr("Previous in %1").arg(arrows.section)
            enabled: index ? arrows.selectedIndex < arrows.lastIndex || !arrows.view.atXEnd :
                             arrows.selectedIndex > 0 || !arrows.view.atXBeginning
            padding: Style.px(8, Window.window)
            background: BrushStroke { gold: false; strength: button.hovered ? 1 : 0.67 }
            contentItem: MaterialIcon {
                name: "chevron_right"
                color: button.enabled ? TsukiTheme.text : TsukiTheme.disabled
                rotation: button.index ? 0 : 180
            }
            onClicked: arrows.step(index ? 1 : -1)
        }
    }
}
