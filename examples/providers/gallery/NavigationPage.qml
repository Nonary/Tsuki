pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Moonlight.Ui 1.0 as Ui

Page {
    id: page
    title: "Navigation"
    subtitle: "Move between pages, expand details or change the input hints."
    Sample {
        theme: page.theme
        title: "Breadcrumbs  /  Pager"
        Ui.Breadcrumbs {
            id: crumbs
            theme: page.theme
            Layout.fillWidth: true
            property int depth: 3
            labels: ["PCs", "Library", "Recent"].slice(0, depth)
            onRequested: index => depth = index + 1
        }
        Ui.Button {
            theme: page.theme
            text: "Show full path"
            enabled: crumbs.depth < 3
            onClicked: crumbs.depth = 3
        }
        Ui.Pager { theme: page.theme; count: 7; Layout.fillWidth: true }
    }
    Sample {
        theme: page.theme
        title: "NavItem  /  Divider"
        Repeater {
            id: items
            property int selectedIndex: 0
            model: ["All games", "Favorites", "Hidden"]
            delegate: Ui.NavItem {
                required property int index
                required property string modelData
                Layout.fillWidth: true
                theme: page.theme
                text: modelData
                detail: ["24", "7", "2"][index]
                selected: index === items.selectedIndex
                onClicked: items.selectedIndex = index
            }
        }
    }
    Sample {
        theme: page.theme
        title: "KeyHint  /  KeyGlyph"
        Ui.Choice {
            id: device
            theme: page.theme
            choices: ["Keyboard", "Xbox", "PlayStation", "Nintendo"]
            Layout.fillWidth: true
        }
        RowLayout {
            spacing: 22
            Ui.KeyHint {
                theme: page.theme
                text: "Select"
                keyLabel: ["Enter", "A", "×", "B"][device.currentIndex]
                gamepad: !!device.currentIndex
                actionable: false
            }
            Ui.KeyHint {
                theme: page.theme
                text: "Back"
                keyLabel: ["Esc", "B", "○", "A"][device.currentIndex]
                gamepad: !!device.currentIndex
                actionable: false
            }
        }
    }
    Sample {
        theme: page.theme
        title: "Disclosure"
        Ui.Disclosure {
            theme: page.theme
            Layout.fillWidth: true
            title: "Advanced options"
            expanded: true
            Ui.CheckBox { theme: page.theme; text: "Show timing graph"; Layout.fillWidth: true }
            Ui.CheckBox { theme: page.theme; text: "Collect diagnostics"; Layout.fillWidth: true }
        }
    }
}
