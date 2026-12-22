pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Moonlight.Ui 1.0 as Ui

Page {
    id: page
    required property url covers
    readonly property bool coversReady: tiles.count === 4 && [0, 1, 2].every(i => {
        const tile = tiles.itemAt(i) as Ui.GameTile
        return tile && tile.coverReady
    })
    title: "Library"
    subtitle: "Select a sample host or a game. The gallery runs entirely offline."
    Sample {
        theme: page.theme
        title: "HostTile"
        property int selectedHost: 0
        id: hosts
        Ui.HostTile {
            theme: page.theme
            Layout.fillWidth: true
            text: "Studio PC"
            detail: "Ethernet"
            status: "Online"
            tone: "success"
            selected: hosts.selectedHost === 0
            onClicked: hosts.selectedHost = 0
        }
        Ui.HostTile {
            theme: page.theme
            Layout.fillWidth: true
            text: "Den PC"
            detail: "Wi-Fi"
            status: "Asleep"
            tone: "warning"
            selected: hosts.selectedHost === 1
            onClicked: hosts.selectedHost = 1
        }
    }
    Sample {
        theme: page.theme
        title: "StreamProfile  /  KeyValue"
        Ui.StreamProfile {
            theme: page.theme
            Layout.fillWidth: true
            resolution: hosts.selectedHost ? "1080p" : "4K"
            fps: hosts.selectedHost ? 60 : 120
            codec: "HEVC"
            kbps: hosts.selectedHost ? 28000 : 96000
            hdr: !hosts.selectedHost
        }
        Ui.KeyValue { theme: page.theme; label: "Selected game"; value: games.titles[games.selection]; Layout.fillWidth: true }
        Ui.KeyValue { theme: page.theme; label: "Next action"; value: hosts.selectedHost ? "Wake PC" : games.selection ? "Play" : "Resume"; Layout.fillWidth: true }
    }
    Sample {
        title: "GameTile"
        theme: page.theme
        Layout.columnSpan: page.columns
        GridLayout {
            id: games
            property int selection: 0
            readonly property var titles: ["Orbit Relay", "Drift Line", "Night Signal", "Desktop"]
            Layout.fillWidth: true
            columns: width < 550 ? 2 : 4
            uniformCellWidths: true
            rowSpacing: 12
            columnSpacing: 12
            Repeater {
                id: tiles
                model: games.titles
                delegate: Ui.GameTile {
                    required property int index
                    required property string modelData
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    theme: page.theme
                    text: modelData
                    objectName: "game" + index
                    selected: games.selection === index
                    cover: index === 3 ? "" : page.covers + ["orbit-relay", "driftline", "night-signal"][index] + ".svg"
                    status: index === 0 && !hosts.selectedHost ? "Running" : ""
                    onClicked: games.selection = index
                }
            }
        }
    }
}
