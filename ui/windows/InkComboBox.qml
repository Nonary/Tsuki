import QtQuick
import QtQuick.Controls
import Moonlight.Ui 1.0 as Ui

Ui.ComboBox {
    theme: TsukiTheme
    id: picker
    hoverEnabled: true
    background: InkField { focused: picker.activeFocus; hovered: picker.hovered }
    popup.background: Washi { InkFrame { anchors.fill: parent; gold: true; weight: 3 } }
    delegate: ItemDelegate {
        required property int index
        width: picker.popup.width
        text: picker.textAt(index)
        highlighted: picker.highlightedIndex === index
        background: RowWash { focused: parent.highlighted; hovered: parent.hovered }
    }
}
