import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Basic
import Moonlight.Ui 1.0 as Ui

Flickable {
    id: page
    required property Ui.Theme theme
    required property string title
    required property string subtitle
    default property alias samples: grid.data
    property int margin: width >= 760 ? 32 : 16
    readonly property int columns: grid.columns
    clip: true
    contentWidth: width
    contentHeight: content.implicitHeight + 2 * margin
    boundsBehavior: Flickable.StopAtBounds
    Basic.ScrollBar.vertical: Basic.ScrollBar {}
    function reveal(item) {
        if (!item || !visible) return
        const y = item.mapToItem(contentItem, 0, 0).y
        if (y - 10 < contentY) contentY = Math.max(0, y - 10)
        else if (y + item.height + 10 > contentY + height)
            contentY = Math.min(contentHeight - height, y + item.height + 10 - height)
    }
    // The body is explicit because the public children go into the sample grid.
    contentItem.data: ColumnLayout {
        id: content
        x: page.margin
        y: page.margin
        width: page.width - 2 * page.margin
        spacing: 22
        Ui.SectionHeader {
            Layout.fillWidth: true
            title: page.title
            subtitle: page.subtitle
            theme: page.theme
        }
        GridLayout {
            id: grid
            columns: width >= 700 ? 2 : 1
            uniformCellWidths: true
            columnSpacing: 16
            rowSpacing: 16
            Layout.fillWidth: true
        }
    }
}
