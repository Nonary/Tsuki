import QtQuick
import Streaming.Ui 1.0 as Ui
import QtQuick.Controls
import QtQuick.Layouts
import "ConsoleStyle.js" as Style

NavigableDialog {
    id: dialog
    objectName: "pluginEditors"
    required property var manager
    required property var consent
    signal returning(string key)
    signal installedFromDetails(string pluginId, string repo)
    property string screen: ""
    property var row: ({})
    property var settingsPage: null
    property bool reloadRequired: false
    property bool installedPlugin: false
    property bool advanced: false
    property string feedback: ""
    property string pendingAction: ""
    property string pendingTarget: ""
    property string returnKey: ""
    property string previousScreen: ""
    // Immutable review snapshot, independent of the live address editor and
    // bridge preview (which is cleared when the trust request starts).
    property var review: ({})
    property var releaseArgs: []
    readonly property bool managerBusy: !!manager && manager.busy
    readonly property bool imported: screen === "repository" && !!row.address &&
        (row.address.startsWith("release:") || row.address.startsWith("zip:"))
    readonly property bool repositoryScreen: screen === "address" || screen === "trust" || screen === "repository"
    readonly property bool removing: screen === "remove" || screen === "removeRepository"
    readonly property bool availableDetails: screen === "details" && !installedPlugin
    readonly property bool canInstall: availableDetails && row.installable === true
    readonly property bool adjustable: installedPlugin && (settingsPage ? config.supports(settingsPage) :
        row.configurable === true && config.supports(row))
    readonly property bool canCancel: !pendingAction || pendingAction === "preview"
    readonly property bool pendingRepairEdit: screen === "config" && !!settingsPage &&
        settingsPage.contract === "video-repair/1" && config.dirty && !reloadRequired
    function px(n) { return Style.px(n, hostWindow); }
    width: Math.min(px(700), Math.max(1, (overlayItem ? overlayItem.width : 700) - px(32)))
    height: Math.min(panel.implicitHeight + topPadding + bottomPadding,
                     Math.max(1, (overlayItem ? overlayItem.height : 540) - px(24)))
    padding: px(26); topPadding: padding
    tabNavigation: false
    closePolicy: Popup.NoAutoClose
    header: null
    footer: null
    enter: Transition {}
    exit: Transition {}

    function present(screenName, data, installed, key) {
        if (visible || pendingAction) return;
        row = data || {}; installedPlugin = installed; returnKey = key;
        // Pin this edit revision through progress, unrelated changes and retries.
        settingsPage = installed && manager.settingsPages ? manager.settingsPages.find(p => p.id === row.id) || null : null;
        releaseArgs = []; source.prerelease = false; source.choice = 0;
        source.address = ""; review = {}; feedback = ""; advanced = false; reloadRequired = false;
        previousScreen = ""; screen = screenName;
        if (screen === "config") config.load(settingsPage || row);
        viewport.contentY = 0;
        open();
    }
    function openDetails(data, installed) { present("details", data, installed, data.id); }
    function openConfig(data) { present("config", data, true, data.id); }
    function openRepository(data) { present("repository", data, false, data.address); }
    function addRepository() { present("address", {}, false, ""); }
    function confirmRemoval(data) { present("remove", data, true, data.id); }
    function showScreen(name, previous) {
        feedback = ""; advanced = false; previousScreen = previous || ""; screen = name;
        if (name === "config") config.load(settingsPage || row);
        viewport.contentY = 0;
        initialFocus();
    }
    function requestPreview() {
        const address = source.address.trim();
        if (!/^https:\/\/[^\s/?#@]+(?:\/[^\s?#]*)?$/i.test(address)) {
            feedback = qsTr("Enter an HTTPS repository address without a username, query or fragment.");
            source.addressControl.forceActiveFocus();
            return;
        }
        if (source.github) previewRelease(address, source.prerelease ? "prerelease" : "stable");
        else { releaseArgs = []; startOperation("preview", [address]); }
    }
    function previewRelease(input, channel) {
        releaseArgs = [input, channel];
        source.choice = 0;
        startOperation("preview", releaseArgs);
    }
    function startOperation(action, args) {
        if (!visible || pendingAction || managerBusy) return;
        feedback = "";
        pendingTarget = action === "install" ? args[1] : args[0] || ""; pendingAction = action;
        (canCancel ? cancelButton : sink).forceActiveFocus();
        manager.run(action, args);
        // A locally rejected or very fast request can complete synchronously.
        settle();
    }
    onManagerBusyChanged: if (!managerBusy) settle()
    function settle() {
        if (!pendingAction || managerBusy) return;
        const action = pendingAction, target = pendingTarget;
        pendingAction = ""; pendingTarget = "";
        const matches = manager.action === action && manager.target === target;
        if (!matches || !manager.ok) {
            if (action === "trust" || action === "install-release") { review = {}; showScreen("address"); }
            if (screen === "config" && (!matches || ["stale_settings", "timeout", "invalid_response",
                    "backend_unavailable", "reload_required"].includes(manager.code))) reloadRequired = true;
            feedback = matches && manager.message ? manager.message : qsTr("The request did not finish. Please try again.");
            initialFocus();
            return;
        }
        if (action === "state") {
            const fresh = manager.installed.concat(manager.providers).find(p => p.id === row.id);
            const page = (manager.settingsPages || []).find(p => p.id === row.id);
            if (!fresh || (settingsPage && !page) || !config.supports(page || fresh)) {
                close();
                return;
            }
            row = fresh; settingsPage = page || null; reloadRequired = false;
            showScreen("config", previousScreen);
        } else if (action === "preview") {
            const p = manager.preview;
            if (!p || !p.address || !p.fingerprint || p.official || (releaseArgs.length && (!p.pin || !p.items || !p.items.length))) {
                feedback = qsTr("Could not confirm this source’s identity. Check the address and try again.");
                initialFocus(); return;
            }
            review = Object.assign({}, p);
            showScreen("trust");
        } else {
            if (action === "install-release") {
                returnKey = source.selected.id;
                installedFromDetails(returnKey, review.address);
            }
            if (action === "install") installedFromDetails(target, row.repo);
            close();
        }
    }
    function back(discard) {
        if (!canCancel) return;
        if (pendingRepairEdit && !discard) {
            feedback = qsTr("Save your changes for the next stream or choose Discard.");
            focusPrimary();
            return;
        }
        if (pendingAction === "preview") {
            pendingAction = ""; pendingTarget = "";
            manager.cancel();
        }
        if (previousScreen && !reloadRequired) {
            const child = screen;
            showScreen(previousScreen);
            Qt.callLater(function() {
                const owner = child === "config" ? primary : child === "remove" ? details.removeControl : removeRepo;
                if (owner.visible && owner.enabled) owner.forceActiveFocus();
            });
        } else close();
    }
    onOpened: initialFocus()
    onClosed: { review = {}; returning(returnKey); }

    function activatePrimary() {
        if (pendingAction || managerBusy) return;
        if (reloadRequired) startOperation("state", []);
        else if (screen === "address") requestPreview();
        else if (screen === "trust" && source.selected)
            startOperation("install-release", releaseArgs.concat([review.pin, source.selected.id]));
        else if (screen === "trust" && review.address && review.fingerprint)
            startOperation("trust", [review.address, review.fingerprint]);
        else if (screen === "remove") startOperation("uninstall", [row.id]);
        else if (screen === "removeRepository") startOperation("remove-repo", [row.address]);
        else if (screen === "config" && adjustable) {
            if (settingsPage) startOperation("save-settings", [row.id, settingsPage.revision, JSON.stringify(config.overrides())]);
            else startOperation("configure", [row.id, JSON.stringify(config.draft)]); // old backend
        }
        else if (canInstall) startOperation("install", Ui.PluginPermissions.installArgs(row));
        else if (screen === "details" && adjustable) showScreen("config", "details");
        else if (imported) {
            releaseArgs = [];
            source.address = row.address.startsWith("release:") ? row.address.slice(8) : "";
            showScreen("address");
        }
        else if (screen === "repository") startOperation("refresh", [row.address]);
    }
    function focusPrimary() { if (primary.visible && primary.enabled) primary.forceActiveFocus(); }
    function initialFocus() {
        if (!opened) return;
        let target = canInstall && primary.enabled ? primary : cancelButton;
        if (screen === "address") target = source.addressControl;
        if (screen === "config" && config.firstControl) target = reloadRequired ? primary : config.firstControl;
        if (target.enabled && target.visible) target.forceActiveFocus(Qt.TabFocusReason);
    }
    function toggleAdvanced() {
        advanced = !advanced;
        if (advanced) Qt.callLater(function() {
            const item = screen === "details" ? details.advancedControl : source.advancedControl;
            viewport.contentY = Math.min(maxScroll(), Math.max(0, item.mapToItem(body, 0, 0).y));
        });
    }
    function maxScroll() { return Math.max(0, viewport.contentHeight - viewport.height); }
    function scrollPage(direction) {
        viewport.contentY = Math.max(0, Math.min(maxScroll(), viewport.contentY + direction * Math.max(px(40), viewport.height * 0.75)));
    }
    function stepFocus(direction) {
        const all = [source.addressControl, source.channelControl, source.fileControl, source.choiceControl].concat(config.controls(), [details.updateControl, details.removeControl,
                     details.advancedControl, source.advancedControl, removeRepo, primary, cancelButton, reset]);
        const stops = all.filter(i => i && i.visible && i.enabled);
        if (!stops.length) return;
        const index = stops.findIndex(i => i.activeFocus);
        const item = stops[(index + direction + stops.length) % stops.length];
        item.forceActiveFocus(direction > 0 ? Qt.TabFocusReason : Qt.BacktabFocusReason);
        if (item !== primary && item !== cancelButton && item !== reset) {
            const y = item.mapToItem(body, 0, 0).y;
            if (y < viewport.contentY) viewport.contentY = y;
            else if (y + item.height > viewport.contentY + viewport.height) viewport.contentY = y + item.height - viewport.height;
        }
    }

    contentItem: FocusScope {
        implicitHeight: panel.implicitHeight
        Keys.onEscapePressed: dialog.back()
        Keys.onBackPressed: dialog.back()
        Keys.onUpPressed: dialog.stepFocus(-1)
        Keys.onDownPressed: dialog.stepFocus(1)
        Keys.onLeftPressed: {
            if (primary.activeFocus) cancelButton.forceActiveFocus();
            else if (!cancelButton.activeFocus) dialog.stepFocus(-1);
        }
        Keys.onRightPressed: {
            if (cancelButton.activeFocus) dialog.focusPrimary();
            else if (!primary.activeFocus) dialog.stepFocus(1);
        }
        Keys.onTabPressed: dialog.stepFocus(1)
        Keys.onBacktabPressed: dialog.stepFocus(-1)
        Keys.onPressed: function(e) {
            if (e.key === Qt.Key_PageUp || e.key === Qt.Key_PageDown) {
                dialog.scrollPage(e.key === Qt.Key_PageUp ? -1 : 1); e.accepted = true;
            }
        }
        Item { id: sink; focus: true }
        ColumnLayout {
            id: panel
            anchors.fill: parent
            spacing: dialog.px(14)
            ColumnLayout {
                spacing: dialog.px(4); Layout.fillWidth: true
                PluginCopy {
                    role: "caption"; font.weight: Font.DemiBold; font.letterSpacing: dialog.px(1)
                    text: dialog.repositoryScreen || dialog.screen === "removeRepository" ? qsTr("REPOSITORIES") :
                          dialog.screen === "config" ? qsTr("CONFIGURATION") : dialog.installedPlugin ? qsTr("INSTALLED PLUGIN") : qsTr("AVAILABLE PLUGIN")
                }
                RowLayout {
                    Layout.fillWidth: true; spacing: dialog.px(12)
                    MaterialIcon {
                        visible: dialog.screen === "details" || dialog.screen === "config"
                        name: dialog.row.icon || "extension"; size: dialog.px(32); color: TsukiTheme.text
                    }
                    PluginCopy {
                        objectName: "pluginEditorTitle"
                        role: "title"; maximumLineCount: 2; elide: Text.ElideRight
                        text: dialog.screen === "address" ? qsTr("Install a plugin or add a repository") : dialog.screen === "trust" ? qsTr("Trust %1?").arg(dialog.review.name || qsTr("this source")) :
                              dialog.screen === "remove" ? qsTr("Uninstall %1?").arg(dialog.row.name || "") :
                              dialog.screen === "removeRepository" ? qsTr("Remove %1?").arg(dialog.row.name || "") : dialog.row.name || ""
                    }
                }
            }
            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: TsukiTheme.outline }
            Flickable {
                id: viewport
                Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredHeight: body.implicitHeight
                Layout.minimumHeight: 1; clip: true
                contentWidth: width; contentHeight: body.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                flickableDirection: Flickable.VerticalFlick
                ScrollBar.vertical: ScrollBar { }
                ColumnLayout {
                    id: body
                    width: viewport.width - dialog.px(10); spacing: dialog.px(12)
                    enabled: !dialog.pendingAction
                    PluginSourcePane { id: source; editor: dialog; Layout.fillWidth: true; visible: dialog.repositoryScreen }
                    PluginConfigPane { id: config; editor: dialog; Layout.fillWidth: true; visible: dialog.screen === "config"; enabled: !dialog.reloadRequired }
                    PluginDetailsPane { id: details; editor: dialog; Layout.fillWidth: true; visible: dialog.screen === "details" }
                    ConsoleButton {
                        id: removeRepo; objectName: "repoRemove"
                        visible: dialog.screen === "repository" && !dialog.row.official
                        text: qsTr("Remove repository…")
                        onClicked: dialog.showScreen("removeRepository", "repository")
                    }
                    PluginCopy {
                        visible: dialog.removing
                        text: dialog.screen === "removeRepository" ? qsTr("This collection will no longer appear in Available. Remove its installed plugins first.") :
                              qsTr("This removes the installed plugin and its saved settings from this device. You can install it again from its collection.")
                    }
                }
            }
            PluginCopy {
                visible: dialog.maxScroll() > 2 && LauncherNavigation.inputMethod !== "mouse" && LauncherNavigation.inputMethod !== "touch"
                role: "caption"
                text: qsTr("%1  Scroll details").arg(dialog.hostWindow && typeof dialog.hostWindow.controllerLabel === "function" ? dialog.hostWindow.controllerLabel("sections") : LauncherNavigation.label("sections", false))
            }
            PluginCopy {
                objectName: "pluginEditorFeedback"
                visible: !!text; role: "secondary"; color: dialog.pendingAction ? TsukiTheme.muted : TsukiTheme.warning
                text: !dialog.pendingAction ? dialog.feedback :
                      dialog.pendingAction === "preview" ? qsTr("Checking repository…") : dialog.pendingAction === "trust" ? qsTr("Checking source identity and adding repository…") :
                      dialog.pendingAction === "state" ? qsTr("Reading settings…") :
                      dialog.pendingAction === "refresh" ? qsTr("Synchronizing collection…") : dialog.pendingAction === "update" ? qsTr("Updating plugin…") :
                      dialog.pendingAction === "install" ? installProgress() : qsTr("Saving changes…")
                function installProgress() {
                    const stage = ({downloading: qsTr("Downloading…"), verifying: qsTr("Verifying…"), installing: qsTr("Installing…"),
                                    saving: qsTr("Saving changes…")})[dialog.manager.phase] || qsTr("Installing plugin…");
                    return dialog.manager.percent >= 0 ? qsTr("%1  %2%").arg(stage).arg(dialog.manager.percent) : stage;
                }
            }
            RowLayout {
                Layout.fillWidth: true; spacing: dialog.px(10)
                ConsoleButton {
                    id: reset; objectName: "pluginDefaults"
                    visible: dialog.screen === "config" && dialog.adjustable
                    enabled: !dialog.pendingAction && !dialog.reloadRequired
                    text: qsTr("Defaults")
                    onClicked: { config.defaults(); dialog.focusPrimary(); }
                }
                Item { Layout.fillWidth: true }
                ConsoleButton {
                    id: cancelButton; objectName: "pluginCancel"
                    enabled: dialog.canCancel
                    text: dialog.pendingRepairEdit ? qsTr("Discard") :
                          dialog.screen === "details" || dialog.screen === "repository" ? qsTr("Close") : qsTr("Cancel")
                    onClicked: dialog.back(true)
                }
                ConsoleButton {
                    id: primary
                    objectName: dialog.availableDetails ? "pluginInstall" : ({address:"repoPreview", trust:"repoTrust", config:"pluginSave", details:"pluginConfigure", repository:"repoRefresh"})[dialog.screen] || "pluginRemove"
                    visible: dialog.availableDetails || dialog.adjustable || (dialog.screen !== "details" && dialog.screen !== "config")
                    enabled: !dialog.pendingAction && !dialog.managerBusy && (!dialog.availableDetails || dialog.canInstall)
                    selected: false
                    text: dialog.reloadRequired ? qsTr("Reload") :
                          dialog.availableDetails ? (dialog.feedback && dialog.canInstall ? qsTr("Retry install") : qsTr("Install")) :
                          dialog.screen === "address" ? qsTr("Review source") : dialog.screen === "trust" ? (source.selected ? qsTr("Trust and install") : qsTr("Trust and add")) :
                          dialog.screen === "config" ? qsTr("Save settings") : dialog.imported ? qsTr("Check another release") : dialog.screen === "repository" ? qsTr("Refresh") :
                          dialog.screen === "remove" ? qsTr("Uninstall") : dialog.screen === "removeRepository" ? qsTr("Remove") : qsTr("Configure")
                    onClicked: dialog.activatePrimary()
                }
            }
        }
    }
}
