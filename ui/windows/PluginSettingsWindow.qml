import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Streaming.Ui 1.0 as Ui
import QtQuick.Templates as T

// No Main.qml, navigation stack, discovery or pairing dependency. This window
// also runs by itself when a package UI is missing or can't offer a form.
Window {
    id: host
    objectName: "pluginSettingsWindow"
    required property var manager
    // The recovery window has its own resources and never loads a scene.
    title: qsTr("Plugin settings · Tsuki")
    width: 820; height: 540
    minimumWidth: 480; minimumHeight: 360
    color: TsukiTheme.canvas
    modality: transientParent ? Qt.WindowModal : Qt.NonModal
    property bool gamepadConnected: false
    property var pages: []
    property var page: null
    property string requested: ""
    property string message: ""
    property bool failed: false
    property bool pending: false
    property bool waitingForManager: false
    readonly property bool hasForm: !!page && !!form.firstControl
    readonly property bool busy: manager.busy || pending
    readonly property bool pendingRepairEdit: !!page && page.contract === "video-repair/1" &&
        form.dirty && !needsReload
    readonly property bool compact: width < 700
    readonly property bool needsReload: failed && ["stale_settings", "invalid_response", "reload_required",
                                                   "backend_unavailable", "timeout"].includes(manager.code)
    FontLoader { source: "assets/Inter.ttf" }

    function px(size) { return Math.round(size * (compact ? 0.8 : 1)); }
    function markPhysicalInput(method) { LauncherNavigation.inputMethod = method; }
    function routePadButton(family, button) {
        LauncherNavigation.inputMethod = "controller";
        if (button === "l" || button === "r") { selectNext(button === "l" ? -1 : 1); return 0; }
        return ({south: Qt.Key_Return, east: Qt.Key_Escape, up: Qt.Key_Up, down: Qt.Key_Down,
                 left: Qt.Key_Left, right: Qt.Key_Right})[button] || 0;
    }
    function openFor(owner) {
        if (!visible) {
            requested = owner || "";
            pages = [];
            page = null;
            form.load({});
            show();
            if (manager.busy) waitingForManager = true;
            else reload();
        } else if (owner && owner !== requested) {
            const index = pages.findIndex(p => p.id === owner);
            if (index >= 0) selectPage(index);
        }
        requestActivate();
    }
    function reload() {
        if (busy) return;
        pending = true;
        message = "";
        manager.run("state", []);
    }
    function selectNext(delta) {
        const next = list.currentIndex + delta;
        if (next >= 0 && next < pages.length) selectPage(next);
    }
    function selectPage(index) {
        if (busy || (page && form.dirty && !needsReload)) {
            if (!busy) message = qsTr("Save or cancel your edits before changing plugins.");
            return;
        }
        failed = false;
        message = "";
        display(index);
    }
    function display(index) {
        page = pages[index] || null;
        list.currentIndex = page ? index : -1;
        form.load(page || {});
        viewport.contentY = 0;
        requested = page ? page.id : "";
    }
    function save() {
        if (!page || !form.canSave || busy || needsReload) return;
        pending = true;
        manager.run("save-settings", [page.id, page.revision, JSON.stringify(form.overrides())]);
    }
    function cancel(discard) {
        if (busy) {
            // The first state read can outlive the window. Closing here
            // abandons no draft and lets openFor wait for that read on reuse.
            if (!page && manager.action !== "save-settings") close();
            return;
        }
        if (pendingRepairEdit && !discard) {
            message = qsTr("Save your changes for the next stream or choose Discard.");
            focusPrimary();
            return;
        }
        if (page && form.dirty && !needsReload) {
            form.load(page);
            message = "";
            list.forceActiveFocus();
        } else close();
    }
    Connections {
        target: host.manager
        function onChanged() {
            const m = host.manager;
            if (!host.visible || m.busy) return;
            if (host.waitingForManager) {
                host.waitingForManager = false;
                host.reload();
                return;
            }
            if (!host.pending) return;
            host.pending = false;
            host.failed = !m.ok;
            host.message = !m.ok || m.action === "save-settings" ? m.message : "";
            if (!m.ok) {
                if (host.needsReload || !host.page) reloadButton.forceActiveFocus();
                else host.focusForm();
                return;
            }
            host.pages = m.settingsPages || [];
            const index = host.pages.findIndex(p => p.id === host.requested);
            if (index < 0 && host.requested)
                host.message = qsTr("This plugin has no settings available. Choose another plugin from the list.");
            host.display(Math.max(0, index));
            if (index < 0) list.forceActiveFocus();
            else host.focusForm();
        }
    }
    function focusForm() { if (form.firstControl) form.firstControl.forceActiveFocus(); }
    function focusPrimary() {
        if (saveButton.enabled) saveButton.forceActiveFocus();
        else cancelButton.forceActiveFocus();
    }
    function stepFocus(direction) {
        const controls = [reloadButton, list].concat(form.controls(), [defaults, cancelButton, saveButton]).filter(c => c && c.enabled && c.visible);
        if (!controls.length) return;
        const i = controls.findIndex(c => c.activeFocus);
        controls[(i + direction + controls.length) % controls.length].forceActiveFocus();
    }
    function ensureFocusVisible() {
        const item = activeFocusItem;
        if (!item || !form.controls().includes(item)) return;
        const y = item.mapToItem(contents, 0, 0).y + contents.y;
        const limit = Math.max(0, viewport.contentHeight - viewport.height);
        if (y < viewport.contentY + 48) viewport.contentY = Math.max(0, y - 64);
        else if (y + item.height > viewport.contentY + viewport.height) {
            // Keep a short viewport from stopping halfway through the title.
            const desired = y + item.height + 12 - viewport.height;
            const titleEnd = contents.y + pageTitle.y + pageTitle.height;
            viewport.contentY = Math.min(limit, desired > contents.y ? Math.max(desired, titleEnd) : desired);
        }
    }
    onActiveFocusItemChanged: Qt.callLater(ensureFocusVisible)
    onClosing: event => {
        if (pending && manager.action === "save-settings") event.accepted = false;
        else if (pendingRepairEdit) { event.accepted = false; cancel(); }
        else { pending = false; waitingForManager = false; }
    }
    Shortcut { sequence: "Ctrl+S"; enabled: host.visible && host.active; onActivated: host.save() }
    Shortcut { sequence: "Escape"; enabled: host.visible && host.active; onActivated: host.cancel() }

    component Action: Ui.Button {
        id: action
        theme: TsukiTheme
        ink: TsukiTheme.buttonInk(action)
        property bool subtle: false
        textOnly: subtle
        font.pixelSize: 16
        implicitHeight: 40
        leftPadding: 14
        Keys.onLeftPressed: host.stepFocus(-1)
        Keys.onRightPressed: host.stepFocus(1)
        Keys.onUpPressed: host.stepFocus(-1)
        Keys.onDownPressed: host.stepFocus(1)
    }

    Washi { anchors.fill: parent }
    ColumnLayout {
        anchors.fill: parent; spacing: 0
        RowLayout {
            Layout.fillWidth: true; Layout.leftMargin: host.px(22); Layout.rightMargin: host.px(16)
            Layout.preferredHeight: host.px(68)
            LauncherMark { size: host.px(24) }
            ConsoleText {
                text: qsTr("Plugin settings")
                font.family: TsukiTheme.displayFace; font.pixelSize: host.px(27)
                Layout.fillWidth: true; elide: Text.ElideRight
            }
            Action {
                id: reloadButton; text: qsTr("Reload"); subtle: true
                enabled: !host.busy && (!form.dirty || host.needsReload)
                objectName: "settingsReload"
                onClicked: host.reload()
            }
        }
        InkLine { seam: true; Layout.preferredHeight: 5; Layout.fillWidth: true }
        RowLayout {
            Layout.fillHeight: true; Layout.fillWidth: true; spacing: 0
            ListView {
                id: list; objectName: "settingsOwners"
                Layout.fillHeight: true; Layout.preferredWidth: Math.min(245, Math.round(host.width * 0.32))
                clip: true; spacing: 4; topMargin: 12; bottomMargin: 12; leftMargin: 10; rightMargin: 10
                model: host.pages; enabled: !host.busy; activeFocusOnTab: true
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar {}
                Keys.onUpPressed: host.selectNext(-1)
                Keys.onDownPressed: host.selectNext(1)
                Keys.onRightPressed: host.focusForm()
                Keys.onReturnPressed: host.focusForm()
                Keys.onEnterPressed: host.focusForm()
                delegate: T.ItemDelegate {
                    id: owner
                    required property int index
                    required property var modelData
                    objectName: "settingsOwner_" + modelData.id
                    readonly property bool selected: list.currentIndex === index
                    width: list.width - 20; padding: host.px(12)
                    implicitHeight: contentItem.implicitHeight + topPadding + bottomPadding
                    hoverEnabled: true
                    Accessible.name: modelData.name
                    Accessible.description: modelData.id
                    Accessible.selected: selected
                    contentItem: Column {
                        spacing: 4
                        ConsoleText {
                            width: parent.width; text: owner.modelData.name; textFormat: Text.PlainText
                            font.family: TsukiTheme.headingFace; font.weight: Font.DemiBold; font.pixelSize: 17
                            wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight
                        }
                        ConsoleText {
                            width: parent.width; text: owner.modelData.id; textFormat: Text.PlainText
                            color: TsukiTheme.muted; font.pixelSize: 12; elide: Text.ElideMiddle
                        }
                    }
                    background: RowWash {
                        focused: owner.selected
                        hovered: owner.hovered
                        ConsoleFocus {
                            focused: owner.selected && list.activeFocus
                        }
                    }
                    onClicked: { list.forceActiveFocus(); host.selectPage(index); }
                }
            }
            Rectangle { color: TsukiTheme.outline; implicitWidth: 1; Layout.fillHeight: true }
            Washi {
                Layout.fillWidth: true; Layout.fillHeight: true
                Flickable {
                    id: viewport
                    onHeightChanged: Qt.callLater(host.ensureFocusVisible)
                    onContentHeightChanged: Qt.callLater(host.ensureFocusVisible)
                    anchors.fill: parent; clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    contentWidth: width; contentHeight: contents.implicitHeight + host.px(44)
                    ScrollBar.vertical: ScrollBar {}
                    ColumnLayout {
                        id: contents
                        x: host.px(24); y: host.px(20); width: parent.width - x * 2; spacing: host.px(18)
                        PluginCopy {
                            id: pageTitle
                            text: host.page ? host.page.name : host.busy ? qsTr("Reading settings…") :
                                  host.failed ? qsTr("Settings unavailable") : qsTr("No configurable plugins")
                            role: "heading"; font.pixelSize: host.px(22)
                        }
                        PluginConfigPane {
                            id: form; editor: host; Layout.fillWidth: true
                            visible: !!host.page; enabled: !host.busy && !host.needsReload
                        }
                    }
                }
            }
        }
        InkLine { seam: true; Layout.preferredHeight: 5; Layout.fillWidth: true }
        PluginCopy {
            Layout.leftMargin: 20; Layout.rightMargin: 20; Layout.topMargin: 8
            visible: !!text; text: host.message; font.pixelSize: 14
            color: host.failed ? TsukiTheme.warning : TsukiTheme.muted
        }
        RowLayout {
            Layout.fillWidth: true; Layout.margins: host.px(14); spacing: 10
            Action {
                id: defaults; objectName: "settingsDefaults"; text: qsTr("Defaults"); subtle: true
                enabled: !!host.page && !host.busy && !host.needsReload
                onClicked: { form.defaults(); host.focusPrimary(); }
            }
            Item { Layout.fillWidth: true }
            Action {
                id: cancelButton; text: host.pendingRepairEdit ? qsTr("Discard") : form.dirty ? qsTr("Cancel") : qsTr("Close")
                enabled: !host.busy
                onClicked: host.cancel(true)
            }
            Action {
                id: saveButton; objectName: "settingsSave"; text: qsTr("Save"); primary: true
                enabled: !!host.page && form.canSave && !host.busy && !host.needsReload
                onClicked: host.save()
            }
        }
    }
}
