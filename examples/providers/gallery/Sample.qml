import QtQuick
import QtQuick.Layouts
import Moonlight.Ui 1.0 as Ui

Ui.Panel {
    id: sample
    required property string title
    default property alias entries: stack.data
    Layout.fillWidth: true
    Layout.minimumWidth: 0
    Layout.fillHeight: true
    padding: 18
    contentItem: Item {
        implicitWidth: body.implicitWidth
        implicitHeight: body.implicitHeight
        ColumnLayout {
            id: body
            width: parent.width
            spacing: sample.theme.gap
            Ui.Label {
                Layout.fillWidth: true
                theme: sample.theme
                role: "caption"
                text: sample.title
                font.weight: Font.DemiBold
                wrapMode: Text.Wrap
                color: theme.accent
            }
            ColumnLayout {
                id: stack
                spacing: sample.theme.gap
                Layout.fillWidth: true
            }
        }
    }
}
