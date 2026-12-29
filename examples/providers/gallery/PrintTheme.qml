pragma ComponentBehavior: Bound
import QtQuick
import Streaming.Ui 1.0 as Ui

// A plugin can replace entire paint delegates and still use the stock controls.
Ui.Theme {
    id: paper
    canvas: "#f3f1e9"
    surface: "#fffef9"
    raised: "#edece5"
    hover: "#e2e9ff"
    line: "#b4bac6"
    text: "#13263d"
    muted: "#495972"
    disabled: "#687384"
    accent: "#214fc2"
    accentText: "#ffffff"
    focus: "#cc480c"
    success: "#006a51"
    warning: "#945000"
    error: "#b1273d"
    radius: 2
    buttonBackground: Component {
        Rectangle {
            readonly property var button: (parent as Ui.Decoration).control
            color: !button.enabled ? paper.raised : button.painted ? paper.accent :
                   button.hovered ? paper.hover : paper.surface
            border.color: button.activeFocus ? paper.focus : button.enabled ? paper.text : paper.line
            border.width: button.activeFocus ? 3 : 1
            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: parent.button.down ? 1 : 3
                color: parent.border.color
            }
        }
    }
    sliderThumb: Component {
        Rectangle {
            color: (parent as Ui.Decoration).control.activeFocus ? paper.focus : paper.accent
            border.color: paper.text
            border.width: 2
            Rectangle { anchors.centerIn: parent; width: 2; height: 10; color: paper.accentText }
        }
    }
}
