import QtQuick

// Both plugin editors and Video write the same revisioned, package-owned
// switch. The timing window belongs to the stream's existing VRR profile.
ConsoleCheckBox {
    id: root
    objectName: "fsrJudderRepair"
    required property var manager
    required property int toleranceUs
    signal failed(string message)
    readonly property var page: (manager.settingsPages || []).find(p =>
        p.id === "core.video-repair.fsr3" && p.contract === "video-repair/1")
    readonly property bool available: !!page && !page.invalid &&
        page.settings.some(s => s.key === "enabled" && s.kind === "boolean")
    readonly property bool active: available && page.config.enabled === true
    property bool saving: false
    text: qsTr("FSR Frame Smoothing")
    description: Qt.platform.os === "linux"
        ? qsTr("Uses AMD FSR to smooth uneven frame timing, including on fixed-refresh displays. PyroWave uses Vulkan. Other codecs use OpenGL. Corrects eligible frames at least %1 ms early or late. Allow up to one extra frame of latency. Reconnect to apply to all hosts.").arg(Number(toleranceUs / 1000).toLocaleString(locale, "f", 2))
        : qsTr("Uses AMD FSR to help absorb microstuttering and judder in games with uneven frame pacing. Currently requires VRR. Can correct frames that arrive more than %1 ms early or late. Allow one extra frame of latency.\n\nUses the VRR frame interval tolerance. The switch applies to all hosts on the next connection.").arg(Number(toleranceUs / 1000).toLocaleString(locale, "f", 2))

    // Display the last confirmed value until the backend acknowledges a save.
    Binding { target: root; property: "checked"; value: root.active }
    onToggled: {
        const requested = checked
        checked = active
        if (!available || requested === active) return
        if (saving || manager.busy) {
            failed(qsTr("Wait for the current plugin change to finish."))
            return
        }
        const overrides = {}
        for (const key of page.overridden) overrides[key] = page.config[key]
        overrides.enabled = requested
        saving = true
        manager.run("save-settings", [page.id, page.revision, JSON.stringify(overrides)])
    }
    Connections {
        target: root.manager
        function onChanged() {
            const m = root.manager
            if (!root.saving || m.busy) return
            root.saving = false
            if (m.ok) return
            root.failed(m.message || qsTr("Could not save FSR Frame Smoothing."))
            if (["stale_settings", "reload_required", "timeout", "invalid_response", "backend_unavailable"].includes(m.code))
                m.run("state", [])
        }
    }
}
