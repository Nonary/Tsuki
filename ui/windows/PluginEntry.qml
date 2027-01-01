import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Templates as T

// One row, with a single details target for the whole description. On small
// panes the actions move underneath rather than squeezing text into a sliver.
ColumnLayout {
    id: entry
    required property var page
    required property var record
    required property string section
    readonly property bool repository: section === "repositories"
    readonly property bool installed: section === "installed"
    readonly property string key: (repository ? record.address : record.id) || ""
    readonly property bool compact: width < (installed ? 650 : 460) * page.density
    // An update, setting change or reinstallation can keep the same ID while
    // changing what the next stream will load. Never attribute an old running
    // revision to the current item. Disabling does not stop a running revision.
    readonly property bool sessionHasId: installed && page.activeIds.indexOf(key) >= 0
    readonly property bool appliesNow: sessionHasId && !!record.revision && page.activeRevisions[key] === record.revision
    readonly property string lifecycle: !installed ? "" : appliesNow ? qsTr("In this stream") :
        sessionHasId ? qsTr("Changes apply next stream") : record.enabled && !issue ? qsTr("Next stream") : ""
    readonly property string updateStatus: {
        if (!installed || !record.updateAvailable) return "";
        if (record.updateCompatible === false && record.updateReason) return qsTr("Update unavailable: %1").arg(record.updateReason);
        return record.latestVersion ? qsTr("Update available · %1").arg(record.latestVersion) : qsTr("Update available");
    }
    readonly property string conflict: repository ? "" : page.contextIssue(record)
    readonly property string issue: conflict || record.reason || ""
    readonly property bool installable: record.installable === undefined ? record.compatible !== false : record.installable
    readonly property bool enableable: record.compatible !== false && !conflict && record.packageStatus !== "damaged"
    readonly property bool focusedOperation: page.onTarget(record, section)
    readonly property bool canChange: !page.busy && !page.needsReload
    readonly property bool failed: focusedOperation && !page.busy && !page.manager.ok
    readonly property bool working: focusedOperation && page.busy
    readonly property alias focusStop: details
    readonly property var stops: [details, channel, install, toggle, configure, update, refresh]
    function previousAction(item) { return page.neighbor(stops, item, -1) }
    function nextAction(item) { return page.neighbor(stops, item, 1) }
    spacing: 0
    Layout.fillWidth: true

    GridLayout {
        Layout.fillWidth: true
        columns: entry.compact ? 1 : 2
        rowSpacing: 3; columnSpacing: 8
        T.Button {
            readonly property string pluginIdentity: entry.uid
            id: details
            objectName: (entry.repository ? "pluginRepo_" : "pluginRow_") + entry.key
            Layout.fillWidth: true; Layout.minimumWidth: 0
            activeFocusOnTab: true; hoverEnabled: true
            property string settingsLabel: entry.record.name || ""
            property string settingsHelp: [entry.record.description, entry.lifecycle, entry.issue, entry.updateStatus].filter(Boolean).join(". ")
            readonly property bool settingsAction: true
            property Item nextInGroup: entry.nextAction(details)
            property Item previousInGroup: null
            function activateSetting() { clicked() }
            Accessible.name: qsTr("Details for %1").arg(settingsLabel)
            Accessible.description: settingsHelp
            leftPadding: 6; rightPadding: 4; topPadding: 10; bottomPadding: 10
            implicitHeight: contentItem.implicitHeight + topPadding + bottomPadding
            background: RowWash { focused: details.activeFocus; hovered: details.hovered }
            contentItem: RowLayout {
                spacing: 12
                Item {
                    Layout.preferredWidth: page.tileSize; Layout.preferredHeight: page.tileSize
                    Layout.alignment: Qt.AlignTop
                    Rectangle {
                        anchors.fill: parent
                        radius: TsukiTheme.radius; color: TsukiTheme.raised
                    }
                    MaterialIcon {
                        anchors.centerIn: parent; width: Math.round(parent.width * 0.59); height: width
                        name: entry.repository ? "inventory_2" : entry.record.icon || "extension"
                        color: entry.repository ? TsukiTheme.success : TsukiTheme.muted
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 3
                    Text {
                        Layout.fillWidth: true; text: entry.record.name || ""; elide: Text.ElideRight
                        font.family: TsukiTheme.headingFace; font.pixelSize: page.titleSize + 2; font.weight: Font.DemiBold
                        color: TsukiTheme.text; textFormat: Text.PlainText; renderType: Text.NativeRendering
                    }
                    Text {
                        Layout.fillWidth: true; text: entry.record.description || ""; wrapMode: Text.Wrap
                        maximumLineCount: 3; elide: Text.ElideRight
                        font.family: TsukiTheme.face; font.pixelSize: page.bodySize; color: TsukiTheme.muted
                        textFormat: Text.PlainText; renderType: Text.NativeRendering
                    }
                    Flow {
                        id: facts
                        Layout.fillWidth: true; spacing: 7
                        Text {
                            width: Math.min(implicitWidth, facts.width)
                            text: entry.repository ? (entry.record.official ? qsTr("Built-in repository") : qsTr("Trusted repository")) :
                                  [entry.record.publisher, entry.record.version ? qsTr("Version %1").arg(entry.record.version) : "",
                                   page.repeatedIds.has(entry.key) ? entry.record.repoName : "",
                                   !entry.installed && !entry.issue && entry.record.compatible !== false ? qsTr("Compatible") : ""].filter(Boolean).join("  ·  ")
                            wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; textFormat: Text.PlainText
                            font.family: TsukiTheme.face; font.pixelSize: page.metaSize; color: TsukiTheme.caption; renderType: Text.NativeRendering
                        }
                        Text {
                            objectName: "pluginLifecycle_" + entry.key
                            visible: !!text; text: entry.lifecycle
                            font.family: TsukiTheme.face; font.pixelSize: page.metaSize
                            color: entry.appliesNow ? TsukiTheme.success : TsukiTheme.caption; renderType: Text.NativeRendering
                        }
                    }
                    Text {
                        Layout.fillWidth: true; visible: !!text; text: entry.issue
                        textFormat: Text.PlainText; font.family: TsukiTheme.face; font.pixelSize: page.metaSize
                        color: TsukiTheme.warning; wrapMode: Text.Wrap; renderType: Text.NativeRendering
                    }
                    Text {
                        Layout.fillWidth: true; visible: !!text && entry.updateStatus !== entry.issue; text: entry.updateStatus
                        textFormat: Text.PlainText; font.family: TsukiTheme.face; font.pixelSize: page.metaSize
                        color: entry.record.updateCompatible === false ? TsukiTheme.warning : TsukiTheme.muted; wrapMode: Text.Wrap; renderType: Text.NativeRendering
                    }
                }
                MaterialIcon { width: page.iconSize; height: width; name: "chevron_right"; color: TsukiTheme.caption }
            }
            Keys.onPressed: event => { event.accepted = page.handleKey(details, event) }
            onClicked: page.showDetails(entry)
        }
        ColumnLayout {
            Layout.alignment: entry.compact ? Qt.AlignLeft : Qt.AlignRight
            Layout.leftMargin: entry.compact ? 6 : 0
            Layout.rightMargin: 4
            spacing: 4
            PluginAction {
                id: channel
                pluginIdentity: entry.uid
                page: entry.page
                objectName: "pluginChannel_" + entry.key
                visible: !entry.repository && !!entry.record.channel
                enabled: entry.canChange
                readonly property bool preview: entry.record.channel === "pre-release"
                text: preview ? qsTr("Channel: Pre-Release") : qsTr("Channel: Stable")
                Accessible.name: qsTr("%1 update channel, %2").arg(entry.record.name || "").arg(preview ? qsTr("Pre-Release") : qsTr("Stable"))
                settingsHelp: preview ? qsTr("Switch to Stable for future updates.") : qsTr("Include Pre-Release versions for this plugin.")
                previousInGroup: entry.previousAction(this); nextInGroup: entry.nextAction(this)
                onClicked: page.perform(entry, this, "channel", [entry.key, entry.record.repo, preview ? "stable" : "pre-release"])
            }
        RowLayout {
            Layout.alignment: entry.compact ? Qt.AlignLeft : Qt.AlignRight
            Layout.leftMargin: 0; Layout.rightMargin: 0
            Layout.bottomMargin: entry.compact ? 8 : 0
            spacing: 6
            PluginAction {
                pluginIdentity: entry.uid
                id: install; page: entry.page; objectName: "pluginInstall_" + entry.key
                visible: !entry.installed && !entry.repository
                enabled: entry.installable && entry.canChange
                text: !entry.installable ? qsTr("Unavailable") : entry.failed ? qsTr("Retry install") : qsTr("Install")
                iconName: entry.installable ? "download" : ""; prominent: enabled
                previousInGroup: entry.previousAction(this); nextInGroup: entry.nextAction(this)
                Accessible.name: !entry.installable ? qsTr("%1 unavailable").arg(entry.record.name) : entry.failed ? qsTr("Retry installing %1").arg(entry.record.name) : qsTr("Install %1").arg(entry.record.name)
                settingsHelp: entry.failed ? page.feedbackText() : entry.issue || qsTr("Install %1. You can turn it on afterwards.").arg(entry.record.name)
                onClicked: page.consent.install(entry.record, (action, args) => page.perform(entry, install, action, args))
            }
            PluginAction {
                pluginIdentity: entry.uid
                id: toggle; page: entry.page; objectName: "pluginToggle_" + entry.key
                visible: entry.installed; enabled: entry.canChange && (!!entry.record.enabled || entry.enableable)
                text: entry.record.enabled ? qsTr("Enabled") : qsTr("Disabled")
                iconName: entry.record.enabled ? "toggle_on" : "toggle_off"; selected: !!entry.record.enabled
                previousInGroup: entry.previousAction(this); nextInGroup: entry.nextAction(this)
                Accessible.name: entry.record.enabled ? qsTr("Disable %1").arg(entry.record.name) : qsTr("Enable %1").arg(entry.record.name)
                Accessible.checkable: true; Accessible.checked: !!entry.record.enabled
                settingsHelp: entry.failed ? page.feedbackText() : entry.issue || qsTr("Changes apply to your next stream.")
                onClicked: page.perform(entry, this, entry.record.enabled ? "disable" : "enable", [entry.key])
            }
            PluginAction {
                pluginIdentity: entry.uid
                id: configure; page: entry.page; objectName: "pluginConfig_" + entry.key
                visible: entry.installed && entry.record.configurable === true
                enabled: entry.canChange; iconName: "settings"; text: qsTr("Configure"); iconOnly: true
                previousInGroup: entry.previousAction(this); nextInGroup: entry.nextAction(this)
                Accessible.name: qsTr("Configure %1").arg(entry.record.name)
                onClicked: page.showConfig(entry, this)
            }
            PluginAction {
                pluginIdentity: entry.uid
                id: update; page: entry.page; objectName: "pluginUpdate_" + entry.key
                visible: entry.installed && !!entry.record.updateAvailable
                enabled: entry.canChange && entry.record.updateCompatible !== false
                text: qsTr("Update"); iconName: "update"
                previousInGroup: entry.previousAction(this); nextInGroup: entry.nextAction(this)
                Accessible.name: qsTr("Update %1").arg(entry.record.name)
                settingsHelp: entry.failed ? page.feedbackText() : entry.record.updateReason || qsTr("Install the latest version.")
                onClicked: page.consent.update(entry.record, (action, args) => page.perform(entry, update, action, args))
            }
            PluginAction {
                pluginIdentity: entry.uid
                id: refresh; page: entry.page; objectName: "pluginRefresh_" + entry.key
                visible: entry.repository && !entry.key.startsWith("release:") && !entry.key.startsWith("zip:"); enabled: entry.canChange
                text: entry.failed ? qsTr("Retry refresh") : qsTr("Refresh"); iconName: "refresh"
                previousInGroup: entry.previousAction(this); nextInGroup: entry.nextAction(this)
                Accessible.name: qsTr("Refresh %1").arg(entry.record.name)
                settingsHelp: entry.failed ? page.feedbackText() : qsTr("Check this repository for new plugins and updates.")
                onClicked: page.perform(entry, this, "refresh", [entry.key])
            }
        }
        }
    }
    RowLayout {
        Layout.fillWidth: true; Layout.leftMargin: 8; Layout.rightMargin: 6; Layout.topMargin: 3; Layout.bottomMargin: 10
        visible: !!feedback.text; spacing: 8
        GameProgressSpinner { visible: entry.working; running: visible; Layout.preferredWidth: 20; Layout.preferredHeight: 20 }
        MaterialIcon {
            visible: !entry.working; width: 18; height: width
            name: entry.failed ? "error_outline" : "check_circle"; color: feedback.color
        }
        Text {
            id: feedback; objectName: "pluginFeedback_" + entry.key
            Layout.fillWidth: true; text: entry.focusedOperation && !page.needsReload ? page.feedbackText() : ""
            font.family: TsukiTheme.face; font.pixelSize: page.bodySize; wrapMode: Text.Wrap
            textFormat: Text.PlainText; color: entry.failed ? TsukiTheme.error : entry.working ? TsukiTheme.muted : TsukiTheme.success
            renderType: Text.NativeRendering
        }
    }
}
