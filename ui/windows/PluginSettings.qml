import QtQuick
import Streaming.Ui 1.0 as Ui
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Templates as T
import "ConsoleStyle.js" as Style
import "ConsoleKeyboardService.js" as Keyboard

ColumnLayout {
    id: root
    required property var manager
    required property var preferences
    property var settingsNavigation
    property var activeIds: []
    property var activeRevisions: ({})
    property bool grayscale: false
    property bool faceSwap: false
    property string category: ""
    readonly property var categories: tab === "available" ?
        Array.from(new Set(source.map(r => r.category).filter(Boolean))).sort() : []
    readonly property bool refining: !!query || filtered || !!category
    property string tab: "installed"
    property bool filtered: false
    property var inbox: null
    property int inboxIndex: 0
    function scanInbox() {
        inboxIndex = 0;
        inbox = manager.localFilters();
    }
    onTabChanged: inbox = null
    readonly property bool desktop: !!settingsNavigation && settingsNavigation.desktopPreferences === true
    readonly property real density: desktop ? 1 : Math.max(0.88, Style.windowScale(Window.window))
    readonly property int bodySize: Math.round((desktop ? 14 : 17) * density)
    readonly property int metaSize: Math.round((desktop ? 13 : 15) * density)
    readonly property int actionSize: Math.round((desktop ? 14 : 16) * density)
    readonly property int titleSize: Math.round((desktop ? 17 : 20) * density)
    readonly property int iconSize: Math.round(18 * density)
    readonly property int tileSize: Math.round(40 * density)
    readonly property int touchSize: Math.round((desktop ? 35 : 41) * density)
    readonly property bool busy: !!manager && !!manager.busy
    readonly property bool ready: !!manager && !!manager.loaded
    readonly property var source: tab !== "core" && manager && manager[tab] || []
    // Provider selection belongs to the package. Its settings belong to the user.
    readonly property var coreSource: Array.from(manager && manager.providers || [])
        .filter(p => tab === "core" || (tab === "installed" && (p.packaged === true || (manager.settingsPages || []).some(page => page.id === p.id))))
    readonly property var coreMatches: coreSource.filter(p => !filtered &&
        [p.name, p.id, p.version, p.contract].join(" ").toLowerCase().includes(query))
    // What several plugins want to control and only one can. A question that is
    // still open also shows on the first page.
    readonly property var choices: Array.from(manager && manager.choices || [])
        .filter(c => tab === "core" || tab === "installed" && c.needed)
    function pluginNames(ids) {
        return ids.map(id => (manager.providers.find(p => p.id === id) || {name: id}).name).join(", ");
    }
    readonly property bool hasSource: source.length > 0 || coreSource.length > 0
    // Only repeat the collection name if the same plugin appears in several
    // sources. The details view always identifies the source before install.
    readonly property var repeatedIds: {
        const seen = new Set(), repeated = new Set();
        if (tab === "available") for (const row of source) {
            if (seen.has(row.id)) repeated.add(row.id); else seen.add(row.id);
        }
        return repeated;
    }
    readonly property string query: search.text.trim().toLowerCase()
    readonly property var matching: {
        const out = [];
        for (const r of source) {
            if (category && r.category !== category) continue;
            if (filtered && (tab === "installed" ? !r.updateAvailable : tab === "available" && (r.compatible === false || contextIssue(r)))) continue;
            if (query && ![r.name, r.id, r.publisher, r.category, r.description, r.repoName].join(" ").toLowerCase().includes(query)) continue;
            out.push(r);
        }
        return out;
    }
    // Bound construction, accessibility nodes and focus stops even when several
    // large repositories are enabled. Search still covers the complete catalog.
    readonly property int pageSize: 24
    property int pageIndex: 0
    readonly property int lastPage: Math.max(0, Math.ceil(matching.length / pageSize) - 1)
    readonly property var displayed: matching.slice(Math.min(pageIndex, lastPage) * pageSize, (Math.min(pageIndex, lastPage) + 1) * pageSize)
    onLastPageChanged: if (pageIndex > lastPage) pageIndex = lastPage
    onQueryChanged: pageIndex = 0
    onFilteredChanged: pageIndex = 0
    function turnPage(amount) {
        pageIndex = Math.max(0, Math.min(lastPage, pageIndex + amount));
        reconcile();
        Qt.callLater(function() { const first = entries.itemAt(0); if (visible && first) first.focusStop.forceActiveFocus(); });
    }
    // Reconcile the visible keys instead of replacing the Repeater model on
    // every bridge notification (progress shares a notifier with inventory).
    // Include source identity: two catalogs may advertise the same plugin ID.
    readonly property var records: {
        const map = Object.create(null);
        for (const r of displayed) map[identity(r)] = r;
        return map;
    }
    function identity(r) { return JSON.stringify(tab === "repositories" ? [tab, r.address] : [tab, r.repo, r.id]); }
    function reconcile() {
        const wanted = displayed.map(identity);
        const keep = new Set(wanted);
        for (let i = keys.count - 1; i >= 0; --i) if (!keep.has(keys.get(i).uid)) keys.remove(i);
        for (let i = 0; i < wanted.length; ++i) {
            if (i < keys.count && keys.get(i).uid === wanted[i]) continue;
            let j = i + 1;
            while (j < keys.count && keys.get(j).uid !== wanted[i]) ++j;
            if (j < keys.count) keys.move(j, i, 1); else keys.insert(i, {uid: wanted[i]});
        }
    }
    onDisplayedChanged: Qt.callLater(reconcile)
    ListModel { id: keys }
    property bool initialized: false
    Component.onCompleted: { initialized = true; loadIfNeeded(); reconcile(); }
    onVisibleChanged: if (initialized) { if (visible) loadIfNeeded(); else recoverFocus = false; }
    function loadIfNeeded() {
        if (visible && manager && typeof manager.run === "function" && !ready && !busy) manager.run("state", []);
    }
    function contextIssue(r) {
        if (grayscale && r.conflictingPreference === "grayscale") return r.enabled ? qsTr("This filter claims exclusive access. Turn off Grayscale or disable the filter.") : qsTr("This filter claims exclusive access. Turn off Grayscale to enable it.");
        if (faceSwap && r.conflictingPreference === "faceSwap") return r.enabled ? qsTr("This mapping claims exclusive access. Turn off the face-button swap or disable the mapping.") : qsTr("This mapping claims exclusive access. Turn off the face-button swap to enable it.");
        return "";
    }
    function openBrowser() {
        recoverFocus = false;
        inbox = null;
        browser.open();
    }
    function setSection(name) {
        if (tab !== name) {
            recoverFocus = false;
            filtered = false; category = ""; pageIndex = 0; search.clear();
            tab = name;
            reconcile();
        }
    }
    function changeTab(name) {
        setSection(name);
        tabButton().forceActiveFocus();
    }
    function canEnable(record) {
        return record.compatible !== false && !contextIssue(record) && record.packageStatus !== "damaged";
    }
    function visitInstalled(key) {
        changeTab("installed");
        const position = matching.findIndex(r => r.id === key);
        if (position < 0) return;
        pageIndex = Math.floor(position / pageSize);
        reconcile();
        Qt.callLater(function() {
            if (!visible || tab !== "installed") return;
            const row = rows.find(i => i.objectName === "pluginRow_" + key);
            if (row) row.forceActiveFocus();
        });
    }
    function tabButton() { return tab === "available" ? availableTab : tab === "repositories" ? repoTab : tab === "core" ? coreTab : installedTab; }
    function handleBack() {
        if (!query && !filtered) return false;
        search.clear(); filtered = false;
        if (search.visible) search.forceActiveFocus(); else tabButton().forceActiveFocus();
        return true;
    }
    function liveStops(group) { return group.filter(i => i && i.visible && i.enabled); }
    function neighbor(group, item, delta) { const stops = liveStops(group); return stops[stops.indexOf(item) + delta] || null; }
    readonly property var groups: {
        const g = [[expandBrowser], [installedTab, availableTab, coreTab, repoTab], [automaticUpdates], [search, filter, localButton, add],
                   [scanFiles, nextFile, installFile], [guestToggle], [pluginGpu], [retryState, viewInstalled]];
        // itemAdded/Removed can follow countChanged. The revision makes this
        // binding observe the ready delegate, including its sibling actions.
        const revision = entries.revision + coreEntries.revision + choiceEntries.revision + gpuEntries.revision + shaderEntries.revision;
        if (choicePanel.visible) for (let i = 0; i < choiceEntries.count; ++i) {
            const choice = choiceEntries.itemAt(i);
            if (choice) for (const o of choice.picks) g.push([o.focusStop]);
        }
        for (let i = 0; i < gpuEntries.count; ++i) {
            const row = gpuEntries.itemAt(i);
            if (row) g.push([row.editor]);
        }
        for (let i = 0; i < shaderEntries.count; ++i) {
            const row = shaderEntries.itemAt(i);
            if (row) g.push([row.editor]);
        }
        g.push([forgetShaders.editor], [forgetMissingGpu]);
        for (let i = 0; i < coreEntries.count; ++i) {
            const row = coreEntries.itemAt(i);
            if (row && (tab === "core" || row.editable)) g.push([row.focusStop]);
        }
        for (let i = 0; i < entries.count; ++i) { const e = entries.itemAt(i); if (e) g.push(e.stops); }
        g.push([prevPage, nextPage], [browse, resetSearch]);
        return g.map(liveStops).filter(row => row.length > 0);
    }
    readonly property var rows: [].concat(...groups)
    function handleKey(item, event) {
        if (!visible) return false;
        const key = event.key;
        if (key === Qt.Key_Left || key === Qt.Key_Right) {
            const sibling = key === Qt.Key_Right ? item.nextInGroup : item.previousInGroup;
            if (sibling && sibling.visible && sibling.enabled) { sibling.forceActiveFocus(); return true; }
        }
        if (key === Qt.Key_Up || key === Qt.Key_Down) {
            const i = groups.findIndex(g => g.indexOf(item) >= 0);
            const next = groups[i + (key === Qt.Key_Up ? -1 : 1)];
            if (next) (next[0] === installedTab ? tabButton() : next[0]).forceActiveFocus();
            return true;
        }
        return settingsNavigation ? settingsNavigation.handleRowKey(item, event) : false;
    }
    function onTarget(row, section) {
        if (editors.visible || !manager || !manager.action || !manager.target || section !== tab) return false;
        const a = manager.action;
        if (section === "repositories") return ["refresh", "trust"].includes(a) && manager.target === row.address;
        if (section === "available") return (a === "install" || a === "channel") && row.id === manager.target && row.repo === operationRepo;
        return ["channel", "update", "enable", "disable", "configure", "save-settings"].includes(a) && row.id === manager.target;
    }
    readonly property bool needsReload: !!manager && !busy && !manager.ok &&
            ["timeout", "invalid_response", "backend_unavailable", "reload_required", "review_required", "stale_settings"].includes(manager.code)
    function feedbackText() {
        if (!manager) return "";
        if (busy) {
            const stage = ({downloading:qsTr("Downloading…"), verifying:qsTr("Verifying…"), installing:qsTr("Installing…"),
                            synchronizing:qsTr("Synchronizing…"), saving:qsTr("Saving changes…")})[manager.phase] || qsTr("Working…");
            return manager.percent >= 0 ? qsTr("%1  %2%").arg(stage).arg(manager.percent) : stage;
        }
        if (!manager.ok) return manager.message || qsTr("Could not complete the request. Please try again.");
        return manager.message || ({install: qsTr("Installed. Turn it on in Installed when you’re ready."), update: qsTr("Plugin updated."),
                 enable: qsTr("Enabled for your next stream."), disable: qsTr("Disabled for your next stream."),
                 uninstall: qsTr("Plugin uninstalled."), refresh: qsTr("Repository refreshed."), trust: qsTr("Repository added."),
                 "remove-repo": qsTr("Repository removed."), configure: qsTr("Settings saved.")})[manager.action] || "";
    }
    // Move focus onto a durable details target while a mutation disables its
    // invoking action. Restore only if the user hasn't already navigated away.
    property bool recoverFocus: false
    property string originName: ""
    property string operationIdentity: ""
    property string operationRepo: ""
    property Item parking: null
    function perform(entry, actionItem, action, args) {
        if (busy || !entry || !actionItem.enabled) return;
        originName = actionItem.objectName; operationRepo = entry.record.repo || "";
        operationIdentity = entry.uid; parking = entry.focusStop; parking.forceActiveFocus(); recoverFocus = true;
        manager.run(action, args);
        if (!busy) Qt.callLater(completeOperation);
    }
    Connections {
        target: root.Window.window
        function onActiveFocusItemChanged() {
            const item = target.activeFocusItem;
            // Qt automatically parks focus on an ancestor scope when the
            // installed catalog row is removed. Only a move to an interactive
            // destination (e.g. another row, category or editor) supersedes us.
            if (root.recoverFocus && item && item !== root.parking &&
                (item.activeFocusOnTab || item.settingsAction === true || item.settingsLabel !== undefined)) root.recoverFocus = false;
        }
    }
    onBusyChanged: if (!busy && recoverFocus) Qt.callLater(completeOperation)
    function completeOperation() {
        if (busy || !recoverFocus || !visible || editors.visible) return;
        recoverFocus = false;
        // Successful install removes the row. Move to a durable confirmation
        // target regardless of whether the Repeater has removed it yet.
        if (retryState.visible) { retryState.forceActiveFocus(); return; }
        if (viewInstalled.visible) { viewInstalled.forceActiveFocus(); return; }
        reconcile();
        const stop = rows.find(i => i.objectName === originName && (!i.pluginIdentity || i.pluginIdentity === operationIdentity));
        if (stop) stop.forceActiveFocus();
        else if (parking && parking.visible) parking.forceActiveFocus();
        else tabButton().forceActiveFocus();
    }
    property string editorIdentity: ""
    property string editorOrigin: ""
    function showDetails(entry) {
        recoverFocus = false; editorIdentity = entry.uid; editorOrigin = entry.focusStop.objectName;
        if (entry.repository) editors.openRepository(entry.record); else editors.openDetails(entry.record, entry.installed);
    }
    function showConfig(entry, owner) { recoverFocus = false; editorIdentity = entry.uid; editorOrigin = owner.objectName; editors.openConfig(entry.record); }
    function restoreEditorFocus(showConfirmation) {
        if (!visible || editors.visible) return;
        if (showConfirmation && viewInstalled.visible) { viewInstalled.forceActiveFocus(); return; }
        reconcile();
        const stop = rows.find(i => i.objectName === editorOrigin && (!i.pluginIdentity || i.pluginIdentity === editorIdentity));
        if (stop) stop.forceActiveFocus();
        else if (tab === "repositories") add.forceActiveFocus();
        else if (browse.visible) browse.forceActiveFocus();
        else tabButton().forceActiveFocus();
    }
    readonly property alias consent: review
    Ui.PluginReview {
        id: review
        onRequested: question.open()
    }
    NavigableDialog {
        id: question
        objectName: "pluginReview"
        title: review.title
        width: Math.min(620, overlayItem ? overlayItem.width - 32 : 620)
        standardButtons: Dialog.Cancel | Dialog.Ok
        contentItem: ScrollView {
            implicitHeight: Math.min(copy.implicitHeight, Math.max(100, (question.overlayItem?.height || 540) - 240))
            contentWidth: availableWidth
            clip: true
            PluginCopy { id: copy; width: parent.width; text: review.message }
        }
        // Let NavigableDialog restore focus before the operation parks it.
        property bool approved: false
        onAccepted: approved = true
        onClosed: {
            if (approved) Qt.callLater(review.accept);
            else review.cancel();
            approved = false;
        }
    }
    PluginBrowser {
        id: browser
        page: root
        editor: editors
        searchField: search
        onListRequested: local => {
            root.category = "";
            if (local) {
                root.setSection("available");
                root.scanInbox();
            }
            // Return to a real control after the modal focus guard unwinds.
            returnFocus = local ? scanFiles : root.tabButton();
            close();
        }
    }
    PluginEditors {
        consent: review
        id: editors; manager: root.manager
        property string newlyInstalled: ""
        // Install requests from details have the same row-local identity as a
        // direct install. A rejected package from one source must never mark
        // an equal plugin ID from another source as failed.
        onPendingActionChanged: if (pendingAction === "install") root.operationRepo = row.repo
        onInstalledFromDetails: (key, repo) => { newlyInstalled = key; root.operationRepo = repo; }
        onReturning: key => {
            const showConfirmation = !!newlyInstalled && key === newlyInstalled;
            newlyInstalled = "";
            if (browser.visible) {
                browser.editorClosed(manager.action === "trust" && manager.ok, showConfirmation ? key : "");
                return;
            }
            if (showConfirmation && manager.action === "install-release") Qt.callLater(root.visitInstalled, key);
            else Qt.callLater(root.restoreEditorFocus, showConfirmation);
        }
    }

    spacing: Math.round(8 * density)
    ColumnLayout {
        Layout.fillWidth: true; Layout.leftMargin: 6; Layout.topMargin: 6; spacing: 2
        RowLayout {
            Layout.fillWidth: true
            Text {
                Layout.fillWidth: true
                text: qsTr("Plugins"); color: TsukiTheme.accent; font.family: TsukiTheme.displayFace
                font.pixelSize: Math.round((root.desktop ? 27 : 30) * root.density); renderType: Text.NativeRendering
            }
            PluginAction {
                id: expandBrowser; objectName: "pluginFullScreen"; page: root
                text: qsTr("Open browser"); iconName: "monitor"
                onClicked: root.openBrowser()
            }
        }
        Text {
            Layout.fillWidth: true
            text: {
                if (root.tab !== "core") return qsTr("Discover and manage extensions for your stream.");
                if (!root.preferences.activeCoreSandbox) return qsTr("Core plugins run natively with full client access.");
                if (Qt.platform.os === "osx")
                    return qsTr("Signed media and offscreen launcher workers run in App Sandbox.")
                if (Qt.platform.os !== "linux" && Qt.platform.os !== "windows")
                    return qsTr("External core plugins are blocked because isolated workers are unavailable on this platform.");
                return qsTr("External core plugins run in isolated workers. Change this in Diagnostics.");
            }
            font.family: TsukiTheme.face; font.pixelSize: root.bodySize; color: TsukiTheme.muted; wrapMode: Text.Wrap; renderType: Text.NativeRendering
        }
    }
    Item {
        Layout.fillWidth: true; implicitHeight: tabStrip.implicitHeight
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: TsukiTheme.line }
        Row {
            id: tabStrip; spacing: 2
            PluginAction {
                id: installedTab; objectName: "pluginTabInstalled"; page: root; text: qsTr("Installed")
                selected: root.tab === "installed"; tabStyle: true; nextInGroup: availableTab
                Accessible.role: Accessible.PageTab; Accessible.selected: selected
                onClicked: root.changeTab("installed")
            }
            PluginAction {
                id: availableTab; objectName: "pluginTabAvailable"; page: root; text: qsTr("Available")
                selected: root.tab === "available"; tabStyle: true; previousInGroup: installedTab; nextInGroup: coreTab
                Accessible.role: Accessible.PageTab; Accessible.selected: selected
                onClicked: root.changeTab("available")
            }
            PluginAction {
                id: coreTab; objectName: "pluginTabCore"; page: root; text: qsTr("Core")
                selected: root.tab === "core"; tabStyle: true; previousInGroup: availableTab; nextInGroup: repoTab
                Accessible.role: Accessible.PageTab; Accessible.selected: selected
                onClicked: root.changeTab("core")
            }
            PluginAction {
                id: repoTab; objectName: "pluginTabRepositories"; page: root; text: qsTr("Repositories")
                selected: root.tab === "repositories"; tabStyle: true; previousInGroup: coreTab
                Accessible.role: Accessible.PageTab; Accessible.selected: selected
                onClicked: root.changeTab("repositories")
            }
        }
    }
    ConsoleCheckBox {
        id: automaticUpdates
        objectName: "automaticPluginUpdates"
        Keys.onPressed: event => { event.accepted = root.handleKey(automaticUpdates, event); }
        visible: root.tab === "installed" && !!root.preferences && !root.preferences.restrictedScene
        settingsNavigation: root.settingsNavigation
        Layout.fillWidth: true
        text: qsTr("Automatically update installed plugins")
        description: qsTr("Check trusted sources every six hours. Updates apply to new streams. Local files stay manual.")
        checked: !!root.preferences && root.preferences.automaticPluginUpdates === true
        onToggled: root.preferences.automaticPluginUpdates = checked
    }
    RowLayout {
        Layout.fillWidth: true; Layout.topMargin: 3; Layout.bottomMargin: 2; spacing: 7
        visible: root.ready && (root.tab !== "installed" || root.hasSource)
        T.TextField {
            id: search; objectName: "pluginSearch"
            visible: root.tab !== "repositories"; Layout.fillWidth: true; Layout.minimumWidth: 50
            Layout.preferredHeight: root.touchSize; verticalAlignment: TextInput.AlignVCenter
            leftPadding: root.iconSize + 18; rightPadding: 8; selectByMouse: true
            color: TsukiTheme.text; selectionColor: TsukiTheme.accent; selectedTextColor: TsukiTheme.accentText
            font.family: TsukiTheme.face; font.pixelSize: root.actionSize; renderType: Text.NativeRendering
            property string settingsLabel: qsTr("Search plugins")
            property string settingsHelp: qsTr("Find a plugin by name, publisher or category.")
            readonly property bool settingsAction: true
            property Item nextInGroup: filter
            property Item previousInGroup: null
            Accessible.name: settingsLabel
            activeFocusOnTab: true
            function activateSetting() {
                if (LauncherNavigation.inputMethod === "controller" || LauncherNavigation.inputMethod === "touch") {
                    Keyboard.openFor(search, root.Window.window, false, null);
                } else {
                    root.reconcile();
                    if (root.tab === "core" && coreEntries.count) coreEntries.itemAt(0).focusStop.forceActiveFocus();
                    else if (entries.count) entries.itemAt(0).focusStop.forceActiveFocus();
                }
            }
            background: InkField {
                focused: search.activeFocus
                MaterialIcon { x: 10; anchors.verticalCenter: parent.verticalCenter; name: "search"; size: root.iconSize; color: TsukiTheme.caption }
                Text {
                    x: search.leftPadding; anchors.verticalCenter: parent.verticalCenter; width: Math.max(0,parent.width - x - 6)
                    text: search.settingsLabel; visible: !search.text && !search.preeditText; elide: Text.ElideRight
                    font: search.font; color: TsukiTheme.caption; renderType: Text.NativeRendering
                }
            }
            Keys.onPressed: event => {
                // Preserve ordinary desktop text editing, including spaces and
                // caret movement. A pad uses left/right for sibling navigation.
                if (event.key === Qt.Key_Space || ((event.key === Qt.Key_Left || event.key === Qt.Key_Right) && search.text && LauncherNavigation.inputMethod !== "controller")) return;
                event.accepted = root.handleKey(search, event);
            }
        }
        PluginAction {
            id: filter; objectName: "pluginFilter"; page: root; visible: search.visible && root.tab !== "core"; previousInGroup: search
            nextInGroup: localButton.visible ? localButton : add
            text: root.tab === "installed" ? qsTr("Updates only") : qsTr("Compatible only")
            iconName: root.filtered ? "check_circle" : "tune"; selected: root.filtered
            Accessible.checkable: true; Accessible.checked: selected
            onClicked: { root.filtered = !root.filtered; forceActiveFocus(); }
        }
        PluginAction {
            id: localButton; objectName: "pluginLocal"; page: root
            visible: root.tab === "available" && !!root.manager && !!root.manager.localFiltersAllowed
            enabled: !root.busy && !root.needsReload
            previousInGroup: filter; nextInGroup: add
            text: qsTr("Local filter")
            selected: !!root.inbox
            onClicked: { if (root.inbox) root.inbox = null; else root.scanInbox(); }
        }
        Text {
            Layout.fillWidth: true; visible: root.tab === "repositories"; text: qsTr("Trusted sources"); color: TsukiTheme.text
            font.family: TsukiTheme.headingFace; font.pixelSize: root.titleSize + 2; font.weight: Font.DemiBold; renderType: Text.NativeRendering
        }
        PluginAction {
            id: add; objectName: "pluginAddRepository"; page: root; visible: root.tab === "repositories" || root.tab === "available"; enabled: !root.busy && !root.needsReload
            previousInGroup: localButton.visible ? localButton : filter
            text: root.tab === "repositories" ? qsTr("Add repository") : qsTr("ZIP or GitHub"); iconName: "add"; prominent: true
            onClicked: { root.recoverFocus = false; root.editorOrigin = objectName; editors.addRepository(); }
        }
    }
    ColumnLayout {
        Layout.fillWidth: true
        visible: localButton.visible && !!root.inbox
        readonly property var files: root.inbox && root.inbox.names || []
        id: localPane
        PluginCopy {
            text: root.inbox && root.inbox.path
                ? (Qt.platform.os === "osx"
                    ? qsTr("Copy a signed App Sandbox .worker and its matching .json into %1, then rescan. New filters start disabled.")
                    : Qt.platform.os === "windows"
                    ? qsTr("Copy a .worker executable and its matching .json into %1, then rescan. Unsigned filters start disabled. Only isolated workers are supported.")
                    : qsTr("Copy a .worker or .so file and its matching .json into %1, then rescan. Unsigned filters start disabled.")).arg(root.inbox.path)
                : qsTr("The local filter folder is unavailable.")
        }
        PluginCopy {
            visible: localPane.files.length > 0
            text: qsTr("Selected filter %1").arg(localPane.files[root.inboxIndex] || "")
        }
        RowLayout {
            PluginAction {
                id: scanFiles; objectName: "pluginLocalScan"; page: root
                text: qsTr("Rescan"); enabled: !root.busy
                nextInGroup: nextFile.visible ? nextFile : installFile
                onClicked: root.scanInbox()
            }
            PluginAction {
                id: nextFile; objectName: "pluginLocalNext"; page: root
                text: qsTr("Next file"); enabled: !root.busy; visible: localPane.files.length > 1
                previousInGroup: scanFiles; nextInGroup: installFile
                onClicked: root.inboxIndex = (root.inboxIndex + 1) % localPane.files.length
            }
            PluginAction {
                id: installFile; objectName: "pluginLocalInstall"; page: root
                text: qsTr("Install filter"); prominent: true; visible: localPane.files.length > 0
                previousInGroup: nextFile.visible ? nextFile : scanFiles
                enabled: !root.busy && !root.needsReload
                onClicked: {
                    const name = localPane.files[root.inboxIndex];
                    review.local(name, (root.inbox.workers || []).includes(name),
                                 root.preferences.pluginGuestAdmin, root.preferences.pluginGpu,
                                 (action, args) => root.manager.run(action, args));
                }
            }
        }
        PluginCopy {
            text: Qt.platform.os === "osx"
                ? qsTr("Each signed worker receives the decoded picture and frame timing in its own App Sandbox.")
                : Qt.platform.os === "windows"
                ? qsTr("Each executable runs in its own AppContainer. It receives the decoded picture and frame timing.")
                : qsTr("Each filter runs in its own sandbox. Only .so libraries use the permissions below. Restart Tsuki after changing guest access.")
        }
        ConsoleCheckBox {
            id: guestToggle
            visible: Qt.platform.os === "linux"
            objectName: "pluginGuestAdminToggle"
            settingsNavigation: root.settingsNavigation
            Layout.fillWidth: true
            text: qsTr("Guest administrator for local filters")
            description: qsTr("Run .so filters as root inside a private user namespace. File and device limits still apply.")
            checked: !!root.preferences.pluginGuestAdmin
            onToggled: root.preferences.pluginGuestAdmin = checked
        }
        ConsoleSettingRow {
            settingsNavigation: root.settingsNavigation
            Layout.fillWidth: true
            editorFocusStop: true
            visible: Qt.platform.os === "linux"
            labelItem: ConsoleText { text: qsTr("GPU for local filters") }
            description: qsTr("Allow .so filters to use one GPU on the next stream. This leaves the display GPU unchanged.")
            editor: AutoResizingComboBox {
                id: pluginGpu
                objectName: "pluginGpu"
                readonly property string saved: root.preferences.pluginGpu || ""
                readonly property var devices: visible ? Array.from(root.preferences.pluginGpus || []) : []
                model: [qsTr("No GPU")].concat(devices.map(pci => root.preferences.pluginGpuLabel(pci)),
                    saved && !devices.includes(saved) ? [qsTr("Unavailable (%1)").arg(saved)] : [])
                function savedIndex() {
                    return !saved ? 0 : devices.includes(saved) ? devices.indexOf(saved) + 1 : devices.length + 1;
                }
                currentIndex: savedIndex()
                onActivated: index => {
                    if (index <= devices.length)
                        root.preferences.pluginGpu = index === 0 ? "" : devices[index - 1];
                    currentIndex = Qt.binding(savedIndex);
                }
                onModelChanged: Qt.callLater(recalculateWidth)
            }
        }
    }
    Rectangle {
        Layout.fillWidth: true; implicitHeight: noticeCol.implicitHeight + 18
        visible: !!notice.text; radius: 6
        color: root.manager && !root.busy && !root.manager.ok ? ("#362b2e") : TsukiTheme.panel
        ColumnLayout {
            id: noticeCol; anchors.left: parent.left; anchors.right: parent.right; anchors.margins: 12; anchors.verticalCenter: parent.verticalCenter; spacing: 7
            RowLayout {
                Layout.fillWidth: true; spacing: 8
                MaterialIcon { size: root.iconSize; name: root.busy ? "info" : root.manager && root.manager.ok ? "check_circle" : "error_outline"; color: notice.color }
                Text {
                    id: notice; objectName: "pluginNotice"; Layout.fillWidth: true
                    text: {
                        const m = root.manager;
                        if (!m) return "";
                        if (root.needsReload) return root.feedbackText();
                        if (!root.ready || m.action === "state") return root.busy ? qsTr("Loading your collection…") : m.action === "state" && !m.ok ? root.feedbackText() : "";
                        if (!m.action || m.action === "preview" || editors.visible) return "";
                        if (root.tab === "available" && m.action === "install-native") return root.feedbackText();
                        if (root.tab === "available" && m.action === "install" && !root.busy && m.ok) return root.feedbackText();
                        if ((root.tab === "core" || root.tab === "installed") && m.action === "choose") return root.feedbackText();
                        if (root.tab === "installed" && m.action === "uninstall" || root.tab === "repositories" && m.action === "remove-repo") return root.feedbackText();
                        return "";
                    }
                    color: root.manager && !root.manager.ok && !root.busy ? TsukiTheme.error : TsukiTheme.muted; font.family: TsukiTheme.face; font.pixelSize: root.bodySize
                    textFormat: Text.PlainText; wrapMode: Text.Wrap; renderType: Text.NativeRendering
                }
            }
            PluginAction {
                id: retryState; objectName: "pluginReload"; page: root; text: qsTr("Reload"); iconName: "refresh"
                visible: root.needsReload || !!root.manager && root.manager.action === "state" && !root.busy && !root.manager.ok
                onClicked: { root.tabButton().forceActiveFocus(); root.manager.run("state", []); }
            }
            PluginAction {
                id: viewInstalled; objectName: "pluginViewInstalled"; page: root; text: qsTr("View installed"); iconName: "inventory_2"
                visible: root.tab === "available" && !!root.manager && ["install", "install-native"].includes(root.manager.action) && root.manager.ok && !root.busy
                onClicked: root.visitInstalled(root.manager.target)
            }
        }
    }
    ColumnLayout {
        id: choicePanel; objectName: "pluginChoices"
        Layout.fillWidth: true; spacing: 12
        visible: root.ready && !root.query && !root.filtered && root.choices.length > 0
        Repeater {
            id: choiceEntries; model: root.choices
            property int revision: 0
            onItemAdded: ++revision
            onItemRemoved: ++revision
            ColumnLayout {
                id: choice; required property var modelData
                readonly property var picks: { const all = [], seen = options.revision; for (let i = 0; i < options.count; ++i) { const o = options.itemAt(i); if (o) all.push(o); } return all; }
                objectName: "pluginChoice_" + modelData.claim
                Layout.fillWidth: true; spacing: 4
                ConsoleText { text: choice.modelData.title; font.weight: Font.DemiBold }
                ConsoleText {
                    objectName: "pluginChoiceHelp_" + choice.modelData.claim
                    Layout.fillWidth: true; wrapMode: Text.Wrap; color: TsukiTheme.muted; textFormat: Text.PlainText
                    text: !choice.modelData.needed ? qsTr("Only one of these plugins can control this.") :
                        choice.modelData.active.length ? qsTr("Only one of these plugins can control this. %1 runs until you pick.").arg(root.pluginNames(choice.modelData.active)) :
                        qsTr("None of them runs. Ask the authors to resolve the conflict or choose one to run.")
                }
                Repeater {
                    id: options; model: choice.modelData.options
                    property int revision: 0
                    onItemAdded: ++revision
                    onItemRemoved: ++revision
                    RowLayout {
                        id: option; required property var modelData
                        readonly property string uid: modelData.id
                        readonly property var record: modelData
                        readonly property Item focusStop: use
                        readonly property bool chosen: !choice.modelData.needed && choice.modelData.active[0] === uid
                        Layout.fillWidth: true; spacing: 8
                        ConsoleText {
                            Layout.fillWidth: true; Layout.minimumWidth: 0; padding: 5
                            wrapMode: Text.WrapAnywhere; textFormat: Text.PlainText
                            text: root.pluginNames([option.uid]) + (option.modelData.runs.length > 1 ?
                                "  ·  " + qsTr("runs with %1").arg(root.pluginNames(option.modelData.runs.filter(id => id !== option.uid))) : "") +
                                "\n" + option.uid
                            Accessible.role: Accessible.StaticText; Accessible.name: text
                        }
                        // Stays enabled when chosen, so that focus has a place to return to.
                        PluginAction {
                            id: use; page: root; objectName: "pluginPick_" + choice.modelData.claim + "_" + option.uid
                            enabled: !root.busy && !root.needsReload
                            selected: option.chosen
                            text: option.chosen ? qsTr("In use") : qsTr("Use"); iconName: option.chosen ? "check_circle" : ""
                            pluginIdentity: option.uid
                            Accessible.role: Accessible.RadioButton; Accessible.checked: option.chosen
                            Accessible.name: qsTr("Use %1 for: %2").arg(root.pluginNames([option.uid])).arg(choice.modelData.title)
                            onClicked: if (!option.chosen) root.perform(option, use, "choose", [choice.modelData.claim, option.uid])
                        }
                    }
                }
            }
        }
    }
    readonly property var drawLibraries: Array.from(manager && manager.providers || [])
        .filter(p => p.drawGpuEligible && p.id.startsWith("core.video-draw."))
    function drawBinding(provider) {
        return provider.id + (provider.drawGpuLibrary ? "@" + provider.drawGpuLibrary : "")
    }
    readonly property var drawGrants: (preferences.drawGpu || "").split(",").filter(e => e.length)
    readonly property bool showDrawGpu: (Qt.platform.os === "linux" || Qt.platform.os === "windows" || Qt.platform.os === "osx") &&
        tab === "core" && ready && !!preferences.activeCoreSandbox
    Repeater {
        id: gpuEntries
        model: root.drawLibraries
        property int revision: 0
        onItemAdded: ++revision
        onItemRemoved: ++revision
        ConsoleSettingRow {
            id: grant
            required property var modelData
            readonly property string owner: modelData.id
            settingsNavigation: root.settingsNavigation
            Layout.fillWidth: true
            editorFocusStop: true
            visible: root.showDrawGpu && (device.options.length > 0 || !!device.saved)
            labelItem: ConsoleText {
                textFormat: Text.PlainText
                text: qsTr("GPU for custom shaders") + "\n" + grant.owner
                      + (grant.modelData.drawGpuLibrary ? "\n" + qsTr("Library %1").arg(grant.modelData.drawGpuLibrary) : "")
            }
            description: qsTr("Give this library and its companion callbacks GPU driver access on the next stream. Choose only libraries you trust. The choice applies to updates.")
            editor: AutoResizingComboBox {
                id: device
                objectName: "drawGpu_" + grant.owner
                readonly property string prefix: root.drawBinding(grant.modelData) + "="
                readonly property string saved: root.drawGrants.find(e => e.startsWith(prefix)) || ""
                readonly property var options: (Qt.platform.os === "windows" || Qt.platform.os === "osx")
                    ? [{ key: prefix + "hardware", label: qsTr("Hardware adapter") }]
                    : Array.from(root.preferences.pluginGpus || []).map(pci => ({
                        key: prefix + pci, label: root.preferences.pluginGpuLabel(pci)
                    }))
                readonly property int match: options.findIndex(e => e.key === saved)
                model: [qsTr("Software only")].concat(options.map(e => e.label),
                    saved && match < 0 ? [qsTr("Unavailable (%1)").arg(saved.slice(prefix.length))] : [])
                function savedIndex() { return !saved ? 0 : match < 0 ? options.length + 1 : match + 1; }
                currentIndex: savedIndex()
                onActivated: index => {
                    if (index >= 0 && index <= options.length) {
                        // A changed library is a new consent decision for this binding.
                        const next = root.drawGrants.filter(e => !e.startsWith(grant.owner + "=")
                                                               && !e.startsWith(grant.owner + "@"));
                        if (index) next.push(options[index - 1].key);
                        root.preferences.drawGpu = next.join(",");
                    }
                    currentIndex = Qt.binding(savedIndex);
                }
                onModelChanged: Qt.callLater(recalculateWidth)
            }
        }
    }
    ShaderResources { id: shaders; preferences: root.preferences }
    Repeater {
        id: shaderEntries
        model: root.drawLibraries.filter(p => p.drawShaderResources && !p.drawGpuLibrary)
        property int revision: 0
        onItemAdded: ++revision
        onItemRemoved: ++revision
        ConsoleSettingRow {
            id: effect
            required property var modelData
            settingsNavigation: root.settingsNavigation
            Layout.fillWidth: true
            editorFocusStop: true
            visible: root.showDrawGpu && !root.preferences.restrictedScene &&
                     root.drawGrants.some(e => e.startsWith(modelData.id + "="))
            labelItem: ConsoleText {
                textFormat: Text.PlainText
                text: qsTr("Optional shader files") + "\n" + effect.modelData.id
            }
            description: qsTr("Share a local shader library only with this version of the effect.")
            editor: PluginAction {
                page: root
                objectName: "chooseShaders_" + effect.modelData.id
                text: qsTr("Choose files")
                function openSettingsEditor() { clicked(); }
                onClicked: shaders.choose(effect.modelData.id)
            }
        }
    }
    ConsoleSettingRow {
        id: forgetShaders
        settingsNavigation: root.settingsNavigation
        Layout.fillWidth: true
        editorFocusStop: true
        visible: root.showDrawGpu && !root.preferences.restrictedScene && !!root.preferences.drawResourceOwner
        labelItem: ConsoleText {
            textFormat: Text.PlainText
            text: qsTr("Saved shader selection") + "\n" + (root.preferences.drawResourceOwner || "")
        }
        description: qsTr("Stop sharing the files on the next stream. The original files stay on your device.")
        editor: PluginAction {
            page: root
            objectName: "forgetShaders"
            text: qsTr("Forget files")
            function openSettingsEditor() { clicked(); }
            onClicked: shaders.forget()
        }
    }
    PluginAction {
        id: forgetMissingGpu
        page: root
        objectName: "forgetMissingGpu"
        readonly property var installed: root.drawGrants.filter(e => root.drawLibraries.some(p => e.startsWith(root.drawBinding(p) + "=")))
        visible: root.showDrawGpu && installed.length < root.drawGrants.length
        text: qsTr("Remove GPU access for missing libraries")
        onClicked: root.preferences.drawGpu = installed.join(",")
    }
    // Only settings are editable here. Package providers never get repository
    // install, enable, update, or uninstall actions.
    ColumnLayout {
        id: corePlugins; objectName: "packagedCorePlugins"
        Layout.fillWidth: true; spacing: 4
        visible: root.ready && root.coreMatches.length > 0
        ConsoleText { text: root.tab === "core" ? qsTr("Core plugins") : qsTr("Included core plugins"); font.weight: Font.DemiBold }
        Repeater {
            id: coreEntries; model: root.coreMatches
            property int revision: 0
            onItemAdded: ++revision
            onItemRemoved: ++revision
            RowLayout {
                id: coreEntry; required property var modelData
                readonly property var record: (root.manager.settingsPages || []).find(p => p.id === modelData.id)
                readonly property bool editable: !!record
                readonly property string repairState: record && !record.invalid && record.contract === "video-repair/1" &&
                    typeof record.config.enabled === "boolean" ? (record.config.enabled ? qsTr("On") : qsTr("Off")) : ""
                readonly property Item focusStop: editable ? configure : coreRow
                readonly property string uid: modelData.id
                Layout.fillWidth: true; spacing: 8
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 0
                    ConsoleText {
                        id: coreRow
                        objectName: "corePlugin_" + coreEntry.uid
                        Layout.fillWidth: true; Layout.minimumWidth: 0
                        padding: 5; wrapMode: Text.WrapAnywhere; textFormat: Text.PlainText
                        text: coreEntry.modelData.name + (coreEntry.repairState ? "  ·  " + coreEntry.repairState : "") +
                              "  ·  " + (coreEntry.modelData.version ?
                              qsTr("Version %1").arg(coreEntry.modelData.version) : qsTr("Version not reported")) +
                              "\n" + coreEntry.uid + "  ·  " + coreEntry.modelData.contract
                        Accessible.role: Accessible.StaticText; Accessible.name: text
                        activeFocusOnTab: root.tab === "core" && !coreEntry.editable
                        readonly property string settingsLabel: coreEntry.modelData.name
                        readonly property string settingsHelp: coreEntry.modelData.packaged ? qsTr("Plugin supplied by the application package.") : qsTr("Component built into this backend.")
                        function activateSetting() {}
                        background: ConsoleFocus { focused: parent.activeFocus; radius: 4 }
                        Keys.onPressed: event => { event.accepted = root.handleKey(coreRow, event); }
                    }
                    PluginDependencies { row: coreEntry.modelData }
                }
                PluginAction {
                    id: configure; page: root
                    objectName: "coreConfigure_" + coreEntry.uid
                    visible: coreEntry.editable
                    enabled: !root.busy && !root.needsReload
                    text: qsTr("Configure"); iconName: "settings"
                    iconOnly: coreEntry.width < 480
                    pluginIdentity: coreEntry.uid
                    Accessible.name: qsTr("Configure %1").arg(coreEntry.modelData.name)
                    onClicked: root.showConfig(coreEntry, configure)
                }
            }
        }
    }
    Repeater {
        id: entries; model: keys
        property int revision: 0
        onItemAdded: ++revision
        onItemRemoved: ++revision
        PluginEntry {
            required property string uid
            page: root; section: root.tab; record: root.records[uid] || ({})
        }
    }
    RowLayout {
        Layout.fillWidth: true; Layout.leftMargin: 6; spacing: 6
        visible: root.lastPage > 0
        Text {
            Layout.fillWidth: true; text: qsTr("Page %1 of %2").arg(root.pageIndex + 1).arg(root.lastPage + 1)
            color: TsukiTheme.muted; font.family: TsukiTheme.face; font.pixelSize: root.bodySize; renderType: Text.NativeRendering
        }
        PluginAction {
            id: prevPage; page: root; objectName: "pluginPreviousPage"; enabled: root.pageIndex > 0
            text: qsTr("Previous"); nextInGroup: nextPage; onClicked: root.turnPage(-1)
        }
        PluginAction {
            id: nextPage; page: root; objectName: "pluginNextPage"; enabled: root.pageIndex < root.lastPage
            text: qsTr("Next"); previousInGroup: prevPage; onClicked: root.turnPage(1)
        }
    }
    Washi {
        id: empty; objectName: "pluginEmptyState"
        Layout.fillWidth: true; implicitHeight: emptyCol.implicitHeight + Math.round(38 * root.density)
        visible: root.ready && !root.matching.length && !root.coreMatches.length && !viewInstalled.visible
        InkFrame { anchors.fill: parent }
        ColumnLayout {
            id: emptyCol; anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.right: parent.right
            anchors.margins: Math.round(20 * root.density); spacing: 6
            MaterialIcon { size: Math.round(30 * root.density); name: !root.source.length ? "extension" : "search"; color: TsukiTheme.caption }
            Text {
                Layout.fillWidth: true; text: root.hasSource ? qsTr("No matching plugins") : root.tab === "core" ? qsTr("No core plugins reported") : root.tab === "installed" ? qsTr("No repository plugins installed") : root.tab === "repositories" ? qsTr("No repositories yet") : qsTr("No more plugins to install")
                color: TsukiTheme.text; font.family: TsukiTheme.headingFace; font.pixelSize: root.titleSize + 2; font.weight: Font.DemiBold; wrapMode: Text.Wrap; renderType: Text.NativeRendering
            }
            Text {
                Layout.fillWidth: true; text: root.hasSource ? qsTr("Try another search or clear your filter.") : root.tab === "core" ? qsTr("The companion backend did not report any core plugins.") : root.tab === "installed" ? qsTr("Explore the collection and install a plugin to get started.") : root.tab === "repositories" ? qsTr("Add a repository to discover plugins.") : qsTr("Discover more by adding a trusted repository.")
                color: TsukiTheme.muted; font.family: TsukiTheme.face; font.pixelSize: root.bodySize; wrapMode: Text.Wrap; renderType: Text.NativeRendering
            }
            PluginAction {
                id: browse; objectName: "pluginBrowseAvailable"; page: root; text: qsTr("Browse available plugins"); iconName: "inventory_2"; prominent: true
                Layout.topMargin: 5; visible: root.tab === "installed" && !root.hasSource
                onClicked: root.changeTab("available")
            }
            PluginAction {
                id: resetSearch; objectName: "pluginClearFilters"; page: root; text: qsTr("Clear filters"); Layout.topMargin: 4
                visible: root.hasSource && (!!root.query || root.filtered)
                onClicked: root.handleBack()
            }
        }
    }
}
