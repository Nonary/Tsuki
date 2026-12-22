import QtQuick
import QtQuick.Layouts
import Moonlight.Ui 1.0 as Ui

Page {
    id: page
    title: "Controls"
    subtitle: "Tune a stream preset, then switch themes. Your choices stay in place."
    signal notify(string message)

    Sample {
        theme: page.theme
        title: "Segments  /  Slider"
        Ui.Label { theme: page.theme; text: "Frame rate" }
        Ui.Segments {
            id: rate
            objectName: "frameRate"
            Layout.fillWidth: true
            theme: page.theme
            choices: ["60 fps", "90 fps", "120 fps"]
            currentIndex: 1
        }
        Ui.KeyValue {
            Layout.fillWidth: true
            theme: page.theme
            label: "Bitrate"
            value: Math.round(bitrate.value) + " Mbps"
        }
        Ui.Slider {
            id: bitrate
            objectName: "bitrate"
            theme: page.theme
            Layout.fillWidth: true
            from: 10; to: 150; value: 80; stepSize: 1
            Accessible.name: "Bitrate in Mbps"
        }
    }
    Sample {
        theme: page.theme
        title: "SettingRow  /  Switch  /  Choice  /  Stepper"
        Ui.SettingRow {
            theme: page.theme
            Layout.fillWidth: true
            title: "High dynamic range"
            Ui.Switch {
                id: hdrSwitch
                theme: page.theme
                checked: true
                Accessible.name: "High dynamic range"
            }
        }
        Ui.Divider { theme: page.theme; Layout.fillWidth: true }
        Ui.SettingRow {
            theme: page.theme
            Layout.fillWidth: true
            title: "Video codec"
            Ui.Choice {
                id: codecPicker
                theme: page.theme
                choices: ["HEVC", "AV1", "H.264"]
                Accessible.name: "Video codec " + text
            }
        }
        Ui.SettingRow {
            theme: page.theme
            Layout.fillWidth: true
            title: "Audio delay"
            Ui.Stepper {
                id: delay
                theme: page.theme
                from: -50; to: 50; stepSize: 5
                suffix: " ms"
                Accessible.name: "Audio delay in ms"
            }
        }
    }
    Sample {
        theme: page.theme
        title: "RadioButton  /  CheckBox"
        Ui.Label { theme: page.theme; text: "Display mode" }
        RowLayout {
            spacing: 18
            Ui.RadioButton { id: fullscreen; theme: page.theme; text: "Fullscreen"; checked: true }
            Ui.RadioButton { theme: page.theme; text: "Windowed" }
        }
        Ui.Divider { theme: page.theme; Layout.fillWidth: true }
        Ui.CheckBox { theme: page.theme; text: "Mute when in background"; checked: true; Layout.fillWidth: true }
    }
    Sample {
        theme: page.theme
        title: "StreamProfile  /  Button"
        Ui.StreamProfile {
            Layout.fillWidth: true
            theme: page.theme
            resolution: "1440p"
            fps: [60, 90, 120][rate.currentIndex]
            kbps: Math.round(bitrate.value) * 1000
            codec: codecPicker.text
            hdr: hdrSwitch.checked
        }
        Ui.Label {
            theme: page.theme
            role: "secondary"
            text: (fullscreen.checked ? "Fullscreen" : "Windowed") + "   ·   " + delay.value + " ms audio delay"
            Layout.fillWidth: true
            wrapMode: Text.Wrap
        }
        Flow {
            Layout.fillWidth: true
            spacing: 8
            Ui.Button { theme: page.theme; primary: true; text: "Preview"; onClicked: page.notify("Preview at " + rate.choices[rate.currentIndex] + " using " + codecPicker.text) }
            Ui.Button { theme: page.theme; checkable: true; text: checked ? "Pinned" : "Pin" }
            Ui.Button { theme: page.theme; enabled: false; text: "Sync" }
        }
    }
}
