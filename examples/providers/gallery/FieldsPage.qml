pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Streaming.Ui 1.0 as Ui

Page {
    id: page
    title: "Text & input"
    subtitle: "Try a filter, validate a name and pick a local profile color."
    Sample {
        theme: page.theme
        title: "TextField  /  TextArea  /  ComboBox"
        Ui.TextField {
            id: name
            Layout.fillWidth: true
            theme: page.theme
            placeholderText: "Profile name"
            Accessible.name: placeholderText
            invalid: !text.trim()
            text: "Living room"
        }
        Ui.Label { theme: page.theme; visible: name.invalid; color: theme.error; text: "Enter a name." }
        Ui.ComboBox {
            id: preset
            objectName: "preset"
            theme: page.theme
            Layout.fillWidth: true
            model: ["Balanced", "Low latency", "High quality", "Custom"]
            Accessible.name: "Stream preset"
        }
        Ui.TextArea {
            Layout.fillWidth: true
            theme: page.theme
            Accessible.name: "Notes"
            placeholderText: "Add notes about this setup"
        }
    }
    Sample {
        theme: page.theme
        title: "SearchField"
        Ui.SearchField {
            id: search
            objectName: "librarySearch"
            Layout.fillWidth: true
            theme: page.theme
            placeholderText: "Find a game"
        }
        Repeater {
            id: results
            model: ["Orbit Relay", "Drift Line", "Night Signal"].filter(t => t.toLowerCase().includes(search.text.trim().toLowerCase()))
            delegate: Ui.Label {
                required property string modelData
                theme: page.theme
                text: modelData
            }
        }
        Ui.EmptyState {
            theme: page.theme
            visible: !results.count
            Layout.fillWidth: true
            title: "No matching games"
            action: "Clear search"
            onRequested: search.reset()
        }
    }
    Sample {
        theme: page.theme
        title: "Swatches  /  ToolTip"
        Ui.Swatches {
            id: picker
            theme: page.theme
            Layout.fillWidth: true
            colors: ["#61c9ad", "#5989ec", "#ab81ee", "#ef808d", "#f5ae58"]
        }
        RowLayout {
            Rectangle { implicitWidth: 14; implicitHeight: 14; radius: 7; color: picker.currentColor }
            Ui.Label { theme: page.theme; text: name.text.trim() || "Untitled"; Layout.fillWidth: true; elide: Text.ElideRight }
            Ui.Button {
                id: colorCode
                theme: page.theme
                text: String(picker.currentColor).toUpperCase()
                leftPadding: 8
                textOnly: true
                onClicked: tip.open()
                Ui.ToolTip {
                    id: tip
                    objectName: "colorHelp"
                    theme: page.theme
                    text: "Hex color for this profile"
                    visible: colorCode.hovered || colorCode.activeFocus
                    timeout: 2400
                }
            }
        }
    }
    Sample {
        theme: page.theme
        title: "Label  /  SectionHeader"
        Ui.SectionHeader {
            theme: page.theme
            Layout.fillWidth: true
            title: "Profile notes"
            subtitle: "Labels render plain text, even when a publisher includes markup."
        }
        Ui.Label { theme: page.theme; text: "<b>Studio</b> & friends"; Layout.fillWidth: true; wrapMode: Text.Wrap }
    }
}
