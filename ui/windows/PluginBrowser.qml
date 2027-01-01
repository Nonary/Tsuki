import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Templates as T
import "ConsoleKeyboardService.js" as Keyboard
import "ConsoleStyle.js" as Style

// A single focus owner for the whole collection. The selected plugin is a
// source-qualified key, never a reference to a recycled ListView delegate.
NavigableDialog {
    id: browser
    objectName: "pluginBrowser"
    required property var page
    required property var editor
    required property var searchField
    signal listRequested(bool local)
    readonly property var manager: page.manager
    readonly property var sections: ["installed", "available", "core", "repositories"]
    readonly property var titles: [qsTr("Installed"), qsTr("Discover"), qsTr("Core"), qsTr("Sources")]
    readonly property int section: sections.indexOf(page.tab)
    readonly property bool pad: LauncherNavigation.inputMethod === "controller"
    readonly property real scaleFactor: Math.max(0.75, Style.scale(width, height))
    readonly property bool small: width < px(1040)
    function px(n) { return Math.round(n * scaleFactor); }
    readonly property int margin: px(small ? 26 : 48)
    readonly property color ice: TsukiTheme.accent
    readonly property color faint: TsukiTheme.muted
    width: overlayItem ? overlayItem.width : 0
    height: overlayItem ? overlayItem.height : 0
    padding: 0; topPadding: 0; margins: 0
    header: null; footer: null
    tabNavigation: false
    closePolicy: Popup.NoAutoClose
    enter: Transition {}
    exit: Transition {}
    background: NightBackdrop {}

    property var remembered: ({})
    property bool menu: false
    property int commandIndex: 0
    property string pending: ""
    property string pendingId: ""
    property bool followOperation: false
    property string feedback: ""
    property bool failed: false
    readonly property bool reload: page.needsReload || (!page.ready && !page.busy && manager.action === "state" && !manager.ok)
    readonly property bool blocked: page.busy || !!pending
    readonly property var items: {
        if (!visible || !page.ready) return [];
        const rows = [];
        if (!page.refining) for (const group of page.choices) {
            for (const option of group.options) {
                const chosen = !group.needed && group.active[0] === option.id;
                rows.push({key: JSON.stringify(["choice", group.claim, option.id]), kind: "choice", record: option,
                    group, chosen, title: page.pluginNames([option.id]), note: group.title,
                    glyph: "tune", status: chosen ? qsTr("In use") : qsTr("Choose")});
            }
        }
        const kind = page.tab;
        if (kind === "installed" && !page.refining && !page.source.length && !page.coreMatches.length) {
            rows.push({key:"browse", kind:"browse", title:qsTr("Discover plugins"), glyph:"auto_awesome",
                       note:qsTr("Browse the collection")});
        }
        for (const r of page.matching) {
            const repo = kind === "repositories";
            const installed = kind === "installed";
            const issue = repo ? "" : page.contextIssue(r) || r.reason || "";
            const imported = repo && (r.address.startsWith("zip:") || r.address.startsWith("release:"));
            const available = r.installable === undefined ? r.compatible !== false : r.installable;
            const note = repo ? (r.official ? qsTr("Built-in catalog") : imported ? qsTr("Imported") : qsTr("Trusted catalog")) :
                [r.category, page.repeatedIds.has(r.id) ? r.repoName : r.publisher].filter(Boolean).join("  ·  ");
            rows.push({key:page.identity(r), kind, record:r, title:r.name, note, issue, imported, available,
                       glyph:repo ? "public" : r.icon || "extension",
                       status:installed ? (r.updateAvailable ? qsTr("Update") : r.enabled ? qsTr("On") : qsTr("Off")) :
                              !repo && !available ? qsTr("Unavailable") : ""});
        }
        for (const r of page.coreMatches) {
            const form = (manager.settingsPages || []).find(p => p.id === r.id);
            const toggle = form && !form.invalid && form.config ? form.config.enabled : undefined;
            rows.push({key:"core:" + r.id, kind:"core", record:r, title:r.name, form,
                       note:form ? qsTr("Included with Tsuki") : r.contract,
                       glyph:form ? "tune" : "extension",
                       status:typeof toggle === "boolean" ? (toggle ? qsTr("On") : qsTr("Off")) : ""});
        }
        return rows;
    }
    readonly property int position: items.length ? Math.max(0, items.findIndex(r => r.key === remembered[page.tab])) : -1
    readonly property var current: items[position] || ({kind:"empty", key:"empty",
        title: !page.ready ? (reload ? qsTr("Plugins unavailable") : qsTr("Loading plugins…")) :
               page.refining ? qsTr("No matches") : page.tab === "core" ? qsTr("No core plugins") :
               page.tab === "repositories" ? qsTr("No sources") : qsTr("Nothing left to install")})
    readonly property var record: current.record || ({})
    readonly property bool installed: current.kind === "installed"
    readonly property bool catalog: current.kind === "available"
    readonly property bool source: current.kind === "repositories"
    readonly property bool core: current.kind === "core"
    readonly property bool configurable: installed && !!record.configurable
    readonly property string primary: {
        if (blocked) return "";
        if (reload) return qsTr("Reload");
        if (!page.ready) return "";
        if (current.kind === "browse") return qsTr("Browse");
        if (current.kind === "choice") return current.chosen ? "" : qsTr("Use");
        if (installed) return record.enabled ? qsTr("Disable") : page.canEnable(record) ? qsTr("Enable") : "";
        if (catalog) return current.available ? qsTr("Install") : qsTr("Details");
        if (core) return current.form ? qsTr("Configure") : "";
        if (source) return current.imported ? qsTr("Review") : qsTr("Refresh");
        return page.refining ? qsTr("Clear filters") : page.tab !== "core" ? qsTr("Add source") : "";
    }
    readonly property string alternate: blocked || reload ? "" : configurable ? qsTr("Configure") :
        installed || (catalog && current.available) || (source && !current.imported) ? qsTr("Details") : ""
    readonly property string summary: {
        if (current.kind === "browse") return qsTr("Add video filters, controller layouts and more. New plugins start disabled.");
        if (current.kind === "empty") return !page.ready ? "" : page.refining ? qsTr("Clear your filters to see the full collection.") :
            page.tab === "core" ? qsTr("The backend reported no core components.") : qsTr("Add a catalog, GitHub release or signed ZIP to find more plugins.");
        if (current.kind === "choice") {
            const group = current.group;
            const active = group.active.length ? qsTr("Current selection · %1").arg(page.pluginNames(group.active)) : qsTr("No selection yet");
            return active + "\n" + qsTr("Runs · %1").arg(page.pluginNames(record.runs));
        }
        if (core) {
            const form = current.form;
            return record.dependencyError || (form && form.invalid ? qsTr("Review your saved settings.") :
                form && form.settings && form.settings.length ? form.settings[0].help || form.settings[0].label :
                [record.id, record.contract].join("   ·   "));
        }
        if (source) return record.official ? record.description || record.name : record.address;
        return record.description || record.details || "";
    }
    readonly property string stateText: {
        if (current.issue) return current.issue;
        if (installed) {
            if (record.updateAvailable) return record.updateCompatible === false ? record.updateReason || qsTr("Update unavailable") :
                qsTr("Update available in Menu") + (record.latestVersion ? "  ·  " + record.latestVersion : "");
            if (page.activeIds.includes(record.id))
                return record.revision && page.activeRevisions[record.id] === record.revision ?
                    (record.enabled ? qsTr("In this stream") : qsTr("In this stream · Off next stream")) : qsTr("Changes apply next stream");
            return record.enabled ? qsTr("Enabled for the next stream") : qsTr("Disabled");
        }
        if (catalog) return current.available ? qsTr("Installs disabled") : qsTr("Unavailable on this device");
        if (core) return !page.preferences.activeCoreSandbox ? qsTr("Native access · Sandboxing off") :
            (current.form ? qsTr("Included with Tsuki") : qsTr("Managed by Tsuki"));
        if (source) return current.note;
        return "";
    }
    readonly property var commands: {
        const result = [];
        function add(key, title, glyph) { result.push({key,title,glyph}); }
        if (configurable) add("details", qsTr("Plugin details"), "info");
        if (installed && record.updateAvailable && record.updateCompatible !== false) add("update", qsTr("Update plugin"), "update");
        if (page.tab !== "repositories") add("search", qsTr("Search"), "search");
        if (page.refining) add("clear", qsTr("Clear filters"), "refresh");
        if (page.tab === "available" || page.tab === "installed")
            add("filter", page.filtered ? qsTr("Show all") : page.tab === "available" ? qsTr("Compatible only") : qsTr("Updates only"), "tune");
        add("add", qsTr("Add plugin or catalog"), "add");
        if (manager.localFiltersAllowed) add("local", qsTr("Import local filter"), "system_update_alt");
        add("list", qsTr("Compact view"), "inventory_2");
        if (page.tab === "available" && page.categories.length > 1) {
            for (const category of page.categories)
                result.push({key:"category", title:category, glyph:"extension", category});
        }
        if (installed) add("remove", qsTr("Uninstall…"), "error_outline");
        return result;
    }
    function select(index) {
        followOperation = false;
        if (menu) {
            commandIndex = Math.max(0, Math.min(commands.length - 1, index));
        } else if (items[index]) {
            remembered = Object.assign({}, remembered, {[page.tab]:items[index].key});
        }
        feedback = ""; failed = false;
        Qt.callLater(reveal);
    }
    function reveal() {
        if (!visible) return;
        list.forceLayout();
        list.positionViewAtIndex(menu ? commandIndex : position, ListView.Contain);
    }
    function switchTo(name) {
        followOperation = false;
        menu = false;
        feedback = ""; failed = false;
        page.setSection(name);
        Qt.callLater(reveal);
    }
    function toggleMenu() {
        if (blocked || reload) return;
        commandIndex = 0; menu = !menu;
        Qt.callLater(reveal);
    }
    function showInstalled(id) {
        switchTo("installed");
        page.filtered = false; page.category = ""; searchField.clear();
        const index = items.findIndex(i => i.kind === "installed" && i.record.id === id);
        if (index >= 0) select(index);
    }
    function editorClosed(trusted, id) {
        if (id) showInstalled(id);
        else if (trusted) switchTo("repositories");
        Qt.callLater(reveal);
    }
    function execute(action, args) {
        if (blocked || (reload && action !== "state")) return;
        feedback = ""; failed = false;
        pendingId = action === "install" ? args[1] : args[0] || "";
        followOperation = true;
        pending = action;
        manager.run(action, args);
        settle();
    }
    function settle() {
        if (!pending || page.busy) return;
        const action = pending;
        pending = "";
        if (!followOperation || !visible) return;
        failed = !manager.ok || action !== manager.action || pendingId !== manager.target;
        if (!failed && action === "install" && visible) showInstalled(pendingId);
        feedback = page.feedbackText();
        Qt.callLater(reveal);
    }
    Connections {
        target: browser.page
        function onBusyChanged() { if (!browser.page.busy) Qt.callLater(browser.settle); }
    }
    function details() {
        if (source) editor.openRepository(record);
        else if (installed || catalog) editor.openDetails(record, installed);
    }
    function runCommand() {
        const command = commands[commandIndex];
        if (!command || blocked) return;
        menu = false;
        feedback = ""; failed = false;
        switch (command.key) {
        case "search": Keyboard.openFor(searchField, hostWindow, false, () => { select(0); return controls; }); break;
        case "filter": page.filtered = !page.filtered; break;
        case "category": page.category = command.category; break;
        case "clear": clearFilters(); break;
        case "details": details(); break;
        case "add": editor.addRepository(); break;
        case "remove": editor.confirmRemoval(record); break;
        case "update": page.consent.update(record, (action, args) => execute(action, args)); break;
        case "local": case "list": listRequested(command.key === "local"); break;
        }
        Qt.callLater(reveal);
    }
    function activate() {
        if (menu) { runCommand(); return; }
        if (!primary) return;
        feedback = ""; failed = false;
        if (reload) execute("state", []);
        else if (current.kind === "browse") switchTo("available");
        else if (catalog && current.available) page.consent.install(record, (action, args) => execute(action, args));
        else if (catalog) details();
        else if (installed) execute(record.enabled ? "disable" : "enable", [record.id]);
        else if (core) editor.openConfig(current.form);
        else if (source && current.imported) details();
        else if (source) execute("refresh", [record.address]);
        else if (current.kind === "choice") {
            const args = [current.group.claim, record.id];
            if (record.revision) args.push(record.revision);
            execute("choose", args);
        } else if (page.refining) clearFilters();
        else editor.addRepository();
    }
    function secondary() {
        if (!alternate || menu) return;
        if (configurable) editor.openConfig(record);
        else details();
    }
    function clearFilters() {
        searchField.clear(); page.category = ""; page.filtered = false;
        Qt.callLater(reveal);
    }
    function back() {
        if (menu) toggleMenu();
        else if (page.refining) clearFilters();
        else close();
    }
    function handlePadAction(action) {
        switch (action) {
        case "back": back(); break;
        case "up": case "down": select((menu ? commandIndex : position) + (action === "up" ? -1 : 1)); break;
        case "l": case "left": case "r": case "right":
            if (menu) toggleMenu();
            else switchTo(sections[(section + (action === "l" || action === "left" ? -1 : 1) + sections.length) % sections.length]);
            break;
        case "confirm": activate(); break;
        case "options": secondary(); break;
        case "done": toggleMenu(); break;
        }
        return true;
    }
    onOpened: {
        menu = false; feedback = ""; failed = false;
        controls.forceActiveFocus();
        Qt.callLater(reveal);
    }
    onClosed: followOperation = false
    onPositionChanged: Qt.callLater(reveal)

    component Copy: Text {
        font.family: TsukiTheme.face
        font.pixelSize: browser.px(21)
        color: TsukiTheme.text
        textFormat: Text.PlainText
        renderType: Text.NativeRendering
        elide: Text.ElideRight
    }
    component Action: T.Button {
        id: actionButton
        property string glyph: ""
        property string key: ""
        property bool emphasized: false
        property bool subtle: false
        focusPolicy: Qt.NoFocus
        hoverEnabled: true
        leftPadding: browser.px(16); rightPadding: leftPadding
        implicitHeight: browser.px(56)
        implicitWidth: contentItem.implicitWidth + leftPadding + rightPadding
        Accessible.name: text
        background: Rectangle {
            radius: browser.px(12)
            color: actionButton.down ? TsukiTheme.pressed : actionButton.emphasized ? browser.ice :
                   actionButton.hovered ? TsukiTheme.hover : actionButton.subtle ? "transparent" : TsukiTheme.raised
        }
        contentItem: Row {
            spacing: browser.px(9)
            MaterialIcon {
                visible: !!actionButton.glyph
                name: actionButton.glyph; size: browser.px(23)
                anchors.verticalCenter: parent.verticalCenter; color: actionText.color
            }
            Rectangle {
                visible: !!actionButton.key
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(height, keyText.implicitWidth + browser.px(12)); height: browser.px(30)
                radius: actionButton.key.length === 1 ? height / 2 : browser.px(6)
                color: actionButton.emphasized ? TsukiTheme.accentText : "#d8e7fa"
                Copy {
                    id: keyText; anchors.centerIn: parent
                    text: actionButton.key; font.weight: Font.Bold; font.pixelSize: browser.px(18)
                    color: actionButton.emphasized ? browser.ice : "#101929"
                }
            }
            Copy {
                id: actionText; anchors.verticalCenter: parent.verticalCenter
                text: actionButton.text; font.weight: Font.DemiBold
                color: actionButton.emphasized ? TsukiTheme.accentText : TsukiTheme.text
            }
        }
    }

    contentItem: FocusScope {
        Item {
            id: controls
            objectName: "pluginBrowserControls"
            focus: true
            readonly property bool repeatPadVertical: true
            Accessible.role: Accessible.List
            Accessible.name: browser.menu ? qsTr("Plugin menu") : browser.titles[browser.section]
            Accessible.description: browser.menu ? (browser.commands[browser.commandIndex] || {}).title || "" :
                [browser.current.title, browser.summary, browser.stateText, browser.primary].filter(Boolean).join(". ")
        }
        Keys.onPressed: event => {
            const action = ({[Qt.Key_Up]:"up", [Qt.Key_Down]:"down", [Qt.Key_Left]:"left",
                [Qt.Key_Right]:"right", [Qt.Key_PageUp]:"l", [Qt.Key_PageDown]:"r",
                [Qt.Key_Return]:"confirm", [Qt.Key_Enter]:"confirm", [Qt.Key_Space]:"confirm",
                [Qt.Key_Escape]:"back", [Qt.Key_Back]:"back", [Qt.Key_Menu]:"done",
                [Qt.Key_Tab]:"done", [Qt.Key_Backtab]:"done", [Qt.Key_X]:"options", [Qt.Key_Y]:"done"})[event.key];
            if (!action) return;
            event.accepted = true;
            if (!event.isAutoRepeat || action === "up" || action === "down") browser.handlePadAction(action);
        }
        RowLayout {
            id: tabs
            anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: browser.margin; rightMargin: browser.margin }
            height: browser.px(96); spacing: browser.px(browser.small ? 4 : 12)
            LauncherMark { size: browser.px(32) }
            Copy { text: qsTr("Plugins"); font.pixelSize: browser.px(33); font.weight: Font.DemiBold }
            Item { Layout.fillWidth: true }
            Copy {
                visible: browser.pad
                color: browser.faint; font.weight: Font.DemiBold; font.pixelSize: browser.px(18)
                text: browser.hostWindow ? browser.hostWindow.controllerLabel("sections").split(" / ")[0] : ""
            }
            Repeater {
                model: browser.titles
                T.Button {
                    id: tab
                    required property int index
                    required property string modelData
                    readonly property bool chosen: browser.section === index
                    objectName: "browserTab_" + browser.sections[index]
                    implicitHeight: browser.px(55)
                    implicitWidth: contentItem.implicitWidth + browser.px(browser.small ? 18 : 32)
                    text: modelData; hoverEnabled: true; focusPolicy: Qt.NoFocus
                    Accessible.role: Accessible.PageTab; Accessible.selected: chosen
                    contentItem: Copy {
                        text: tab.text; font.weight: Font.DemiBold
                        font.pixelSize: browser.px(browser.small ? 19 : 22)
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                        color: tab.chosen || tab.hovered ? "white" : browser.faint
                    }
                    background: Item {
                        SectionUnderline {
                            visible: tab.chosen || tab.hovered
                            height: browser.px(4)
                        }
                    }
                    onClicked: browser.switchTo(browser.sections[index])
                }
            }
            Copy {
                visible: browser.pad
                color: browser.faint; font.weight: Font.DemiBold; font.pixelSize: browser.px(18)
                text: browser.hostWindow ? browser.hostWindow.controllerLabel("sections").split(" / ")[1] || "" : ""
            }
        }
        ColumnLayout {
            anchors { left: parent.left; top: tabs.bottom; bottom: footer.top; margins: browser.margin; topMargin: browser.px(14); bottomMargin: browser.px(18) }
            width: Math.round(parent.width * (browser.small ? 0.415 : 0.37))
            spacing: browser.px(14)
            RowLayout {
                Layout.fillWidth: true
                Copy {
                    Layout.fillWidth: true; Layout.minimumWidth: 0
                    font.pixelSize: browser.px(18); font.weight: Font.DemiBold; color: browser.ice
                    font.letterSpacing: browser.px(1)
                    text: browser.menu ? qsTr("MENU") :
                          (browser.page.query || browser.page.category || (browser.page.filtered ?
                           (browser.catalog ? qsTr("Compatible") : qsTr("Filtered")) : browser.titles[browser.section])).toUpperCase()
                }
                Copy {
                    text: list.count ? qsTr("%1 / %2").arg(list.currentIndex + 1).arg(list.count) : ""
                    font.pixelSize: browser.px(18); color: browser.faint
                }
            }
            ListView {
                id: list; objectName: "pluginBrowserList"
                Layout.fillWidth: true; Layout.fillHeight: true; Layout.minimumHeight: 0
                clip: true; spacing: browser.px(10)
                boundsBehavior: Flickable.StopAtBounds
                onHeightChanged: Qt.callLater(browser.reveal)
                keyNavigationEnabled: false; highlightMoveDuration: 0; highlightResizeDuration: 0
                model: browser.menu ? browser.commands.length : browser.items.length
                currentIndex: browser.menu ? browser.commandIndex : browser.position
                Accessible.name: browser.menu ? qsTr("Plugin menu") : browser.titles[browser.section]
                Accessible.description: browser.current.title + ". " + browser.summary + ". " + browser.stateText
                ScrollBar.vertical: ScrollBar { width: browser.px(5) }
                delegate: T.Button {
                    id: cell
                    required property int index
                    readonly property var dataRow: (browser.menu ? browser.commands : browser.items)[index] || ({})
                    readonly property bool chosen: ListView.isCurrentItem
                    width: list.width - browser.px(8)
                    height: browser.px(browser.menu ? 64 : 88)
                    padding: browser.px(14)
                    focusPolicy: Qt.NoFocus; hoverEnabled: true
                    Accessible.name: [dataRow.title, dataRow.note, dataRow.status].filter(Boolean).join(". ")
                    Accessible.role: Accessible.ListItem; Accessible.selected: chosen
                    background: Rectangle {
                        radius: browser.px(14)
                        color: cell.chosen ? TsukiTheme.selectedCard : cell.hovered ? TsukiTheme.cardHover : TsukiTheme.card
                    }
                    contentItem: RowLayout {
                        spacing: browser.px(13)
                        MaterialIcon {
                            name: cell.dataRow.glyph || "extension"
                            size: browser.px(browser.menu ? 25 : 32)
                            color: cell.chosen ? "#154465" : browser.ice
                        }
                        ColumnLayout {
                            Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: browser.px(3)
                            Copy {
                                Layout.fillWidth: true; Layout.minimumWidth: 0
                                text: cell.dataRow.title || ""; font.weight: Font.DemiBold
                                font.pixelSize: browser.px(22)
                                color: cell.chosen ? TsukiTheme.selectedInk : TsukiTheme.text
                            }
                            Copy {
                                Layout.fillWidth: true; Layout.minimumWidth: 0
                                visible: !!text; text: cell.dataRow.note || ""
                                color: cell.chosen ? TsukiTheme.selectedCaption : browser.faint; font.pixelSize: browser.px(18)
                            }
                        }
                        Copy {
                            visible: !!text; text: cell.dataRow.status || ""
                            font.weight: Font.DemiBold; font.pixelSize: browser.px(17)
                            color: cell.chosen ? "#163959" : cell.dataRow.issue ? TsukiTheme.warning : browser.ice
                        }
                    }
                    onClicked: {
                        browser.select(index);
                        if (browser.menu) browser.runCommand();
                    }
                }
            }
        }
        ColumnLayout {
            id: info
            anchors { left: parent.left; right: parent.right; bottom: footer.top; rightMargin: browser.margin; bottomMargin: browser.px(30) }
            anchors.leftMargin: parent.width * (browser.small ? 0.49 : 0.46)
            spacing: browser.px(12)
            Copy {
                Layout.fillWidth: true
                text: [browser.current.note, browser.record.version ? "v" + browser.record.version : ""].filter(Boolean).join("   ·   ")
                visible: !!text; font.pixelSize: browser.px(20); font.weight: Font.DemiBold; color: browser.ice
            }
            Copy {
                objectName: "pluginBrowserTitle"
                Layout.fillWidth: true; Layout.minimumWidth: 0
                text: browser.current.title || ""
                font.pixelSize: browser.px(browser.small ? 36 : 48); font.weight: Font.DemiBold
                wrapMode: Text.Wrap; maximumLineCount: 2
            }
            Copy {
                Layout.fillWidth: true; Layout.minimumWidth: 0
                text: browser.summary; visible: !!text
                font.pixelSize: browser.px(23); color: "#d6e2f4"
                wrapMode: Text.Wrap; maximumLineCount: 3
            }
            Copy {
                objectName: "pluginBrowserStatus"
                Layout.fillWidth: true; Layout.minimumWidth: 0
                text: browser.reload || browser.blocked && browser.followOperation ? browser.page.feedbackText() : browser.feedback || browser.stateText
                visible: !!text; wrapMode: Text.Wrap; maximumLineCount: 3
                color: browser.failed || browser.reload ? TsukiTheme.error :
                       browser.current.issue ? TsukiTheme.warning : browser.ice
                font.pixelSize: browser.px(20); font.weight: Font.Medium
            }
        }
        RowLayout {
            id: footer
            anchors { bottom: parent.bottom; left: parent.left; right: parent.right; leftMargin: browser.margin; rightMargin: browser.margin }
            height: browser.px(96); spacing: browser.px(browser.small ? 6 : 14)
            Action {
                objectName: "browserConfirm"
                visible: !!text; emphasized: true
                key: browser.pad ? browser.hostWindow.controllerLabel("confirm") : qsTr("Enter")
                text: browser.menu ? qsTr("Select") : browser.primary
                onClicked: browser.activate()
            }
            Action {
                visible: !!text && !browser.menu
                key: browser.pad ? browser.hostWindow.controllerLabel("options") : "X"
                text: browser.alternate
                onClicked: browser.secondary()
            }
            Action {
                objectName: "browserMenu"
                key: browser.pad ? browser.hostWindow.controllerLabel("done") : "Y"
                visible: !browser.menu && !browser.blocked && !browser.reload
                text: qsTr("Menu")
                onClicked: browser.toggleMenu()
            }
            Item { Layout.fillWidth: true }
            Action {
                objectName: "browserBack"
                key: browser.pad ? browser.hostWindow.controllerLabel("back") : qsTr("Esc")
                text: !browser.menu && browser.page.refining ? qsTr("Clear") : qsTr("Back")
                subtle: true
                onClicked: browser.back()
            }
        }
    }
}
