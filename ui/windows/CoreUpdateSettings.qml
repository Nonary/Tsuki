import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "ConsoleStyle.js" as Style

ColumnLayout {
    id: root
    required property var updater
    property var settingsNavigation: null
    spacing: Style.px(6, Window.window)
    readonly property var report: updater ? updater.report : ({})
    readonly property var modules: report.modules || []
    readonly property var configured: modules.filter(m => m.configured)
    readonly property var offered: configured.filter(m => m.available)
    readonly property var errors: modules.filter(m => m.error)
    readonly property bool busy: !!updater && !!updater.operation
    readonly property var selected: configured.find(m => m.id === selectedId)
    property string selectedId: ""
    onConfiguredChanged: if (!configured.some(m => m.id === selectedId)) selectedId = ""
    // Keep Off reachable if the operator removes every publisher pin.
    readonly property bool showPolicy: !!configured.length || (!!report.mode && report.mode !== "off")
    readonly property var rows: !updater ? [] : [
        ...(report.channel ? [channel] : []),
        ...(showPolicy ? [policy] : []),
        ...(configured.length ? [target, check, install] : []),
        ...(selected && selected.can_rollback ? [rollback] : []),
        reload, forgetAccess
    ]
    readonly property string notice: {
        if (!updater) return "";
        const held = configured.find(m => m.approval);
        if (held)
            return report.mode === "install"
                ? qsTr("Auto-update paused for %1 because its permissions changed. Review in Settings → About.").arg(held.id)
                : qsTr("%1 requests new permissions. Review in Settings → About.").arg(held.id);
        if (updater.error || errors.length)
            return qsTr("Some core modules need attention. Open Settings → About.");
        if (offered.length)
            return qsTr("Core module updates are available in Settings → About.");
        if (updater.selections.length)
            return qsTr("Core modules changed. Restart Tsuki when convenient.");
        return "";
    }

    ConsoleText {
        Layout.fillWidth: true
        role: "heading"
        text: qsTr("Core module updates")
    }
    ConsoleText {
        Layout.fillWidth: true
        role: "secondary"
        wrapMode: Text.Wrap
        text: root.configured.length
            ? qsTr("Tsuki verifies signed modules before selecting them. Restart Tsuki to use all changes. Your current stream continues.")
            : root.busy ? qsTr("Loading modules…")
            : root.updater && root.updater.error ? qsTr("Module information is unavailable.")
            : root.report.channel ? qsTr("No module releases are configured for this channel yet.")
            : qsTr("No module sources configured. Set STREAMING_MODULES to the trusted configuration file before starting Tsuki.")
    }
    ConsoleSettingRow {
        Layout.fillWidth: true
        editorFocusStop: true
        settingsNavigation: root.settingsNavigation
        visible: !!root.report.channel
        labelItem: ConsoleText { text: qsTr("Module update channel") }
        description: qsTr("Each channel keeps its own selected versions and rollback history. Changes apply the next time each module starts.")
        editor: AutoResizingComboBox {
            id: channel
            objectName: "coreUpdateChannel"
            model: [{key: "stable", label: qsTr("Stable")},
                    {key: "pre-release", label: qsTr("Pre-Release")}]
            enabled: !root.busy
            textRole: "label"; valueRole: "key"
            function savedIndex() { return Math.max(0, model.findIndex(m => m.key === root.report.channel)); }
            currentIndex: savedIndex()
            onActivated: {
                if (currentValue !== root.report.channel)
                    root.updater.run("channel", currentValue);
                currentIndex = Qt.binding(savedIndex);
            }
            onModelChanged: Qt.callLater(recalculateWidth)
        }
    }
    ConsoleText {
        objectName: "coreUpdateChannelDetails"
        Layout.fillWidth: true
        role: "secondary"
        wrapMode: Text.Wrap
        visible: !!root.report.channel
        text: root.configured.length && !root.errors.length && !root.updater?.error
              && root.configured.every(m => m.published === false && m.selected === m.bundled)
            ? qsTr("No compatible releases on this channel yet. Tsuki is using bundled modules.")
            : qsTr("Stable contains tested releases. Pre-Release gets new builds first. Automatic checks run every four hours while Tsuki is open.")
    }
    ConsoleSettingRow {
        Layout.fillWidth: true
        editorFocusStop: true
        settingsNavigation: root.settingsNavigation
        visible: root.showPolicy
        labelItem: ConsoleText { text: qsTr("Automatic module updates") }
        description: qsTr("While Tsuki is open, check for updates or install signed releases from all configured sources.")
        editor: AutoResizingComboBox {
            id: policy
            objectName: "coreUpdatePolicy"
            model: [{key: "off", label: qsTr("Off")}, {key: "check", label: qsTr("Notify only")},
                    {key: "install", label: qsTr("Install updates")}]
                .filter(m => root.configured.length || m.key === "off" || m.key === root.report.mode)
            enabled: !root.busy
            textRole: "label"; valueRole: "key"
            function savedIndex() { return Math.max(0, model.findIndex(m => m.key === root.report.mode)); }
            currentIndex: savedIndex()
            onActivated: {
                root.updater.run("policy", currentValue);
                currentIndex = Qt.binding(savedIndex);
            }
            onModelChanged: Qt.callLater(recalculateWidth)
        }
    }
    ConsoleText {
        Layout.fillWidth: true
        role: "caption"
        wrapMode: Text.Wrap
        visible: !!text
        text: [root.report.last_check ? qsTr("Last check %1").arg(new Date(root.report.last_check * 1000).toLocaleString(Qt.locale(), Locale.ShortFormat)) : "",
               root.report.next_check ? qsTr("Next check %1").arg(new Date(root.report.next_check * 1000).toLocaleString(Qt.locale(), Locale.ShortFormat)) : ""]
              .filter(Boolean).join(" · ")
    }
    ConsoleSettingRow {
        Layout.fillWidth: true
        editorFocusStop: true
        visible: !!root.configured.length
        settingsNavigation: root.settingsNavigation
        labelItem: ConsoleText { text: qsTr("Module") }
        description: qsTr("Choose an individual module to see its selected version and rollback options.")
        editor: AutoResizingComboBox {
            id: target
            objectName: "coreUpdateTarget"
            model: [{id: "", label: qsTr("All modules")}].concat(root.configured.map(m => ({
                id: m.id, label: m.available ? qsTr("%1 · %2 available").arg(m.id).arg(m.available) : m.id
            })))
            textRole: "label"; valueRole: "id"
            function savedIndex() { return Math.max(0, model.findIndex(m => m.id === root.selectedId)); }
            currentIndex: savedIndex()
            onActivated: {
                root.selectedId = currentValue;
                currentIndex = Qt.binding(savedIndex);
            }
            onModelChanged: Qt.callLater(recalculateWidth)
        }
    }
    ConsoleText {
        objectName: "coreUpdateVersions"
        Layout.fillWidth: true
        role: "secondary"
        textFormat: Text.PlainText
        wrapMode: Text.WrapAnywhere
        visible: !!root.configured.length
        text: root.selected ? [root.selected.id, qsTr("Bundled %1").arg(root.selected.bundled),
            qsTr("Selected %1").arg(root.selected.selected),
            root.selected.requires_native_mode ? qsTr("This native provider stays inactive in the sandbox.") :
            root.selected.contract === "client-worker/3" ? qsTr("Runs in its own sandbox on the next start.") : "",
            root.selected.available ? qsTr("Available %1").arg(root.selected.available) : ""].filter(Boolean).join(" · ")
            : [qsTr("%1 configured · %2 updates available").arg(root.configured.length).arg(root.offered.length)]
              .concat(root.offered.map(m => qsTr("%1  %2 → %3").arg(m.id).arg(m.selected).arg(m.available))).join("\n")
    }
    SettingsAction {
        id: check
        objectName: "coreUpdateCheck"
        settingsNavigation: root.settingsNavigation
        visible: !!root.configured.length
        enabled: !root.busy
        text: root.selected ? qsTr("Check this module") : qsTr("Check all modules")
        onClicked: root.updater.run("check", root.selectedId)
    }
    ConsoleText {
        Layout.fillWidth: true
        role: "secondary"
        wrapMode: Text.Wrap
        visible: !!text
        text: root.selected?.approval ? qsTr("This plugin requests permission to send new or different data to your paired PC. Your current version stays installed until you approve.") :
            !root.selected && root.offered.some(m => m.approval) ? qsTr("Choose an individual module to review new access. Update all skips changes awaiting approval.") : ""
    }
    SettingsAction {
        id: install
        objectName: "coreUpdateInstall"
        settingsNavigation: root.settingsNavigation
        visible: !!root.configured.length
        enabled: !root.busy && (root.selected ? !!root.selected.available : !!root.offered.length)
        text: root.selected?.approval ? qsTr("Approve and update") : root.selected ? qsTr("Update this module") : qsTr("Update all modules")
        ToolTip.text: qsTr("Check again and install the latest compatible signed releases.")
        onClicked: root.selected?.approval ? root.updater.run("approve", root.selected.approval) : root.updater.run("update", root.selectedId)
    }
    SettingsAction {
        id: forgetAccess
        objectName: "forgetViewerPermissions"
        settingsNavigation: root.settingsNavigation
        visible: !!root.updater && typeof root.updater.forgetViewerPermissions === "function"
        enabled: !root.busy
        text: qsTr("Reset remembered playback approvals")
        onClicked: root.updater.forgetViewerPermissions()
    }
    SettingsAction {
        id: rollback
        objectName: "coreUpdateRollback"
        settingsNavigation: root.settingsNavigation
        visible: !!root.selected && root.selected.can_rollback
        enabled: !root.busy
        text: qsTr("Roll back this module")
        ToolTip.text: qsTr("Select the previous verified version or the bundled version.")
        onClicked: root.updater.run("rollback", root.selectedId)
    }
    ConsoleText {
        Layout.fillWidth: true
        role: "secondary"
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        visible: !!text
        text: !root.updater ? ""
            : root.updater.operation === "channel" ? qsTr("Switching module channels…")
            : root.updater.operation === "update" ? qsTr("Downloading and verifying modules…")
            : root.updater.operation === "rollback" ? qsTr("Restoring the previous version…")
            : root.busy ? qsTr("Updating module information…")
            : root.updater.selections.length
                ? qsTr("Changed modules include %1. Restart Tsuki when convenient.").arg(root.updater.selections.join(", ")) : ""
    }
    ConsoleText {
        objectName: "coreUpdateError"
        Layout.fillWidth: true
        role: "secondary"; color: TsukiTheme.warning
        textFormat: Text.PlainText
        wrapMode: Text.WrapAnywhere
        visible: !!text
        text: [root.updater ? root.updater.error : ""].concat(root.errors.map(m => m.id + " · " + m.error)).filter(Boolean).join("\n")
    }
    SettingsAction {
        id: reload
        settingsNavigation: root.settingsNavigation
        enabled: !root.busy
        text: root.configured.length ? qsTr("Verify selected modules") : qsTr("Reload module sources")
        onClicked: root.updater.run("status", "")
    }
}
