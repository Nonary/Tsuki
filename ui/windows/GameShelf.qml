import QtQuick
import QtQuick.Controls
import QtQuick.Window 2.2
import "ConsoleStyle.js" as Style

ListView {
    id: shelf
    property bool reducedMotion: false
    property string selectedAppId: ""
    property bool modelChanging: false
    // Keep the selected cover identifiable when focus moves to navigation.
    property bool showCurrent: activeFocus
    signal selectionChanged()
    signal pointerSelected()
    signal moveUp()
    signal moveDown()
    signal playRequested()
    signal detailsRequested()
    orientation: ListView.Horizontal
    clip: true
    activeFocusOnTab: true
    readonly property int inset: Style.px(8, Window.window)
    leftMargin: inset
    rightMargin: leftMargin
    spacing: Style.px(26, Window.window)
    boundsBehavior: Flickable.StopAtBounds
    highlightMoveDuration: shelf.reducedMotion ? 0 : 120
    highlightRangeMode: ListView.ApplyRange
    preferredHighlightBegin: leftMargin
    preferredHighlightEnd: width - rightMargin

    // Fit a whole number of covers at the current density. Fractional end
    // covers made the final game look unavailable after a window resize.
    function fittedHeight(items, maximum) {
        const strip = Math.max(1, width - 2 * inset);
        const poster = Math.max(1, (maximum - 2 * inset) * Style.coverRatio);
        const slots = Math.max(1, Math.min(items, Math.ceil((strip + spacing) / (poster + spacing) - 0.22)));
        return Math.max(1, Math.min(maximum, Math.floor(((strip + spacing) / slots - spacing) / Style.coverRatio + 2 * inset)));
    }
    function revealSelection() {
        if (!visible || !showCurrent || currentIndex < 0 || !width || !height) return;
        forceLayout();
        if (!currentItem) return;
        if (currentItem.x - contentX < inset)
            contentX = currentItem.x - inset;
        else if (currentItem.x + currentItem.width - contentX > width - inset)
            contentX = currentItem.x + currentItem.width - width + inset;
    }
    onWidthChanged: Qt.callLater(revealSelection)
    onHeightChanged: Qt.callLater(revealSelection)
    onShowCurrentChanged: if (showCurrent) Qt.callLater(revealSelection)
    onVisibleChanged: if (visible) Qt.callLater(revealSelection)

    function currentApp() { return model && currentIndex >= 0 && currentIndex < model.count ? (model.get(currentIndex) || ({})) : ({}) }
    function updateSelection() {
        if (modelChanging) return
        selectedAppId = currentApp().appid || ""
        selectionChanged()
    }
    function restoreSelection(wanted) {
        var row = model.indexOfApp(wanted || selectedAppId)
        if (row < 0 && count > 0) row = Math.min(Math.max(currentIndex, 0), count - 1)
        currentIndex = row
        modelChanging = false
        updateSelection()
    }
    function queueRestore() { Qt.callLater(restoreSelection) }
    onCurrentIndexChanged: updateSelection()
    onActiveFocusChanged: if (activeFocus) {
        selectionChanged()
        Qt.callLater(revealSelection)
    }
    Connections {
        target: shelf.model
        function onRowsAboutToBeInserted() { shelf.modelChanging = true }
        function onRowsAboutToBeRemoved() { shelf.modelChanging = true }
        function onModelAboutToBeReset() { shelf.modelChanging = true }
        function onLayoutAboutToBeChanged() { shelf.modelChanging = true }
        function onRowsInserted() { shelf.queueRestore() }
        function onRowsRemoved() { shelf.queueRestore() }
        function onModelReset() { shelf.queueRestore() }
        function onLayoutChanged() { shelf.queueRestore() }
        function onDataChanged() { shelf.selectionChanged() }
    }
    function step(delta) {
        if (!count) return
        currentIndex = Math.max(0, Math.min(count - 1, currentIndex + delta))
        positionViewAtIndex(currentIndex, ListView.Contain)
        pointerSelected()
    }
    Keys.onLeftPressed: if (currentIndex > 0) decrementCurrentIndex()
    Keys.onRightPressed: if (currentIndex < count - 1) incrementCurrentIndex()
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Home || event.key === Qt.Key_End) {
            currentIndex = event.key === Qt.Key_Home ? 0 : count - 1
            event.accepted = true
        }
    }
    Keys.onUpPressed: moveUp()
    Keys.onDownPressed: moveDown()
    Keys.onReturnPressed: event => { if (!event.isAutoRepeat) playRequested() }
    Keys.onEnterPressed: event => { if (!event.isAutoRepeat) playRequested() }
    Keys.onSpacePressed: event => { if (!event.isAutoRepeat) playRequested() }
    Keys.onMenuPressed: detailsRequested()
    delegate: Item {
        id: tile
        required property int index
        required property var model
        readonly property bool current: shelf.currentIndex === index && shelf.showCurrent
        readonly property bool selected: current && shelf.activeFocus && !LauncherNavigation.pointer
        width: poster.width
        height: shelf.height
        Accessible.role: Accessible.ListItem
        Accessible.name: model.name
        Accessible.selected: current
        Accessible.description: [model.running ? qsTr("Running") : "", model.hidden ? qsTr("Hidden") : ""].filter(Boolean).join(", ")
        Accessible.onPressAction: { select(); shelf.playRequested() }
        function select() {
            shelf.currentIndex = index
            shelf.pointerSelected()
        }
        GameCover {
            id: poster
            y: shelf.inset
            height: Math.max(0, parent.height - 2 * y)
            title: tile.model.name
            artwork: tile.model.boxart || ""
            Rectangle {
                anchors.fill: parent
                color: "black"
                opacity: tile.current || pointer.containsMouse ? 0 : 0.12
            }
            Column {
                anchors.right: parent.right; anchors.top: parent.top
                anchors.margins: Style.px(7, shelf.Window.window)
                spacing: Style.px(4, shelf.Window.window)
                Repeater {
                    model: [qsTr("Running"), qsTr("Hidden")]
                    delegate: Rectangle {
                        required property int index
                        required property string modelData
                        visible: index === 0 ? !!tile.model.running : !!tile.model.hidden
                        width: Math.min(poster.width - Style.px(14, shelf.Window.window), stateLabel.implicitWidth + Style.px(14, shelf.Window.window))
                        height: stateLabel.implicitHeight + Style.px(6, shelf.Window.window)
                        radius: Style.px(5, shelf.Window.window)
                        color: TsukiTheme.canvas
                        ConsoleText {
                            id: stateLabel
                            anchors.centerIn: parent
                            role: "caption"; font.weight: Font.DemiBold
                            width: Math.max(0, parent.width - Style.px(14, shelf.Window.window))
                            elide: Text.ElideRight
                            text: parent.modelData
                            color: parent.index === 0 ? TsukiTheme.success : TsukiTheme.muted
                        }
                    }
                }
            }
            InkFrame {
                anchors.fill: parent
                anchors.margins: -shelf.inset + 1
                visible: tile.current || pointer.containsMouse
                weight: tile.selected ? shelf.inset + 2 : shelf.inset
                gold: true
                opacity: tile.current ? 1 : 0.54
            }
            MouseArea {
                id: pointer
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                ToolTip.visible: containsMouse && !pressed
                ToolTip.delay: 550
                ToolTip.text: Style.plainTooltip(tile.model.name)
                onClicked: function(mouse) {
                    tile.select()
                    if (mouse.button === Qt.RightButton) shelf.detailsRequested()
                }
                onDoubleClicked: function(mouse) { if (mouse.button === Qt.LeftButton) { tile.select(); shelf.playRequested() } }
                onPressAndHold: function(mouse) { if (mouse.button === Qt.LeftButton) { tile.select(); shelf.detailsRequested() } }
            }
        }
    }
}
