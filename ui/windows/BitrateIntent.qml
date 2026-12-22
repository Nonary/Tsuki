import QtQuick

// Recommendations are requested rates, never calibration measurements.
QtObject {
    property int streamWidth: 1280
    property int streamHeight: 720
    property int fps: 60
    property string codec: ""
    property bool hdr: false
    property bool unlocked: false
    property int manualKbps: 0 // zero selects automatic; never sent to transport
    readonly property bool pyro: codec.startsWith("pyrowave")
    readonly property bool full: codec.endsWith("444")
    readonly property int recommended: clamp(recommend())
    function recommend() {
        let pixels = streamWidth * streamHeight;
        if (pyro) {
            // 35 dB at two display heights, from the PyroWave author's regression.
            // Copyright 2025 Hans-Kristian Arntzen; see LICENSE-PyroWave.
            let c = full ? [719.659360640365, 51.9223145866537, -522.3229212980714, 104.10383129754959, 605.6153091742109, 87.26139899802612, -306.13390524230874, -110.39755862218644] : [611.9945665176643, 87.22375978784984, -374.2744854882103, 138.525763156332, 404.3879014230974, -64.04327593791751, -194.8035057145124, -12.904253458542499], x = Math.sqrt(Math.max(921600, Math.min(8294400, pixels)) * 1e-6) - 2, estimate = 0;
            for (let i = c.length - 1; i >= 0; i--)
                estimate = estimate * x + c[i];
            return 5000 * Math.ceil(Math.floor(estimate * 8 * fps * (hdr ? 1.2 : 1)) / 5000);
        }
        let table = [[640 * 360, 1], [854 * 480, 2], [1280 * 720, 5], [1920 * 1080, 10], [2560 * 1440, 20], [3840 * 2160, 40]], factor = 1;
        for (let i = 1; i < table.length && pixels > table[i - 1][0]; ++i) {
            let a = table[i - 1], b = table[i];
            factor = a[1] + Math.min(1, (pixels - a[0]) / (b[0] - a[0])) * (b[1] - a[1]);
        }
        return 1000 * Math.round(factor * (full ? 2 : 1) * (fps <= 60 ? fps : 60 * Math.sqrt(fps / 60)) / 30);
    }
    readonly property int stepSize: pyro ? 5000 : 500
    readonly property int from: stepSize
    readonly property int to: pyro ? 3000000 : unlocked ? 500000 : 150000
    readonly property int value: manualKbps || recommended
    function clamp(n) {
        return Math.max(from, Math.min(to, Math.round(n / stepSize) * stepSize));
    }
    function changedFamily() {
        if (manualKbps)
            manualKbps = clamp(manualKbps);
    }
    function restore(saved) {
        manualKbps = Number.isInteger(saved) && saved > 0 && saved <= 3000000 ? clamp(saved) : 0;
    }
    signal settingsCommitted(int kbps)
}
