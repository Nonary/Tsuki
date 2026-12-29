import QtQuick
import QtQuick.Layouts
import Streaming.Ui 1.0 as Ui

Page {
    id: page
    title: "Telemetry"
    subtitle: "Explore a sample trace. All values on this page are simulated."
    property int frame: 0
    property var latency: [13, 12, 13, 12, 14, 16, 14, 14, 13, 16, 18, 27, 15, 17, 14, 14, 16, 15, 12, 11, 11, 13, 12, 14, 13, 15, 16, 13, 12]
    Sample {
        theme: page.theme
        title: "Metric  /  Sparkline"
        Ui.Metric {
            theme: page.theme
            label: "Round-trip time"
            value: String(page.latency[page.latency.length - 1])
            unit: "ms"
            tone: "accent"
        }
        Ui.Sparkline {
            theme: page.theme
            Layout.fillWidth: true
            samples: page.latency
            Accessible.name: "Sample round-trip time history in milliseconds"
        }
        Ui.Switch { id: play; theme: page.theme; text: "Play sample" }
        Timer {
            interval: 300
            running: play.checked && page.visible
            repeat: true
            onTriggered: {
                ++page.frame
                const next = Math.round(15 + 3 * Math.sin(page.frame * 0.6) + 2 * Math.cos(page.frame * 0.23))
                page.latency = page.latency.slice(1).concat([next])
            }
        }
    }
    Sample {
        theme: page.theme
        title: "Breakdown"
        Ui.Metric { theme: page.theme; label: "Processing time"; value: split.total.toFixed(1); unit: "ms" }
        Ui.Breakdown {
            id: split
            theme: page.theme
            Layout.fillWidth: true
            unit: "ms"
            segments: [{label: "Encode", value: 3.7, tone: "accent"},
                       {label: "Decode", value: 2.2, tone: "warning"},
                       {label: "Render", value: 1.4, tone: "error"}]
        }
    }
    Sample {
        theme: page.theme
        title: "LevelMeter"
        Ui.LevelMeter {
            theme: page.theme
            Layout.fillWidth: true
            bars: 36
            level: volume.value
            Accessible.name: "Sample audio level"
        }
        Ui.Slider { id: volume; theme: page.theme; Layout.fillWidth: true; value: 0.83; stepSize: 0.01; Accessible.name: "Sample volume" }
    }
    Sample {
        title: "RangeSlider"
        theme: page.theme
        Ui.KeyValue {
            theme: page.theme
            Layout.fillWidth: true
            label: "Refresh range"
            value: Math.round(refresh.first.value) + "–" + Math.round(refresh.second.value) + " Hz"
        }
        Ui.RangeSlider {
            id: refresh
            objectName: "refreshRange"
            theme: page.theme
            Layout.fillWidth: true
            from: 30; to: 144; stepSize: 1
            first.value: 48; second.value: 120
            Accessible.name: "Refresh range in Hz"
        }
    }
}
