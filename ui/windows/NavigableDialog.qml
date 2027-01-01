import QtQuick 2.0
import QtQuick.Controls 2.5
import QtQuick.Window 2.2
import "PopupFocus.js" as PopupFocus
import "ConsoleStyle.js" as Style

Dialog {
    id: dialog
    readonly property var hostWindow: dialog.ApplicationWindow.window || (parent && parent.Window.window) || null
    property Item returnFocus: null
    property Item fallbackFocus: null
    property Item lastModalFocus: null
    property var previousModal: null
    readonly property var overlayItem: Overlay.overlay
    property bool tabNavigation: true
    modal: true
    focus: true
    padding: Style.px(32, hostWindow)
    font.family: TsukiTheme.face
    font.pixelSize: Style.typeSize("body", hostWindow)
    background: Washi {
        color: TsukiTheme.surface
        InkFrame { anchors.fill: parent; weight: 7 }
    }
    Overlay.modal: Rectangle { color: "#a6000000" }
    anchors.centerIn: Overlay.overlay
    topPadding: title.length ? 0 : Style.px(32, hostWindow)
    header: ConsoleText {
        text: dialog.title; textFormat: Text.PlainText
        font.family: TsukiTheme.displayFace
        font.pixelSize: Style.typePx(28, dialog.hostWindow)
        color: TsukiTheme.text
        visible: text.length > 0; wrapMode: Text.Wrap
        leftPadding: dialog.leftPadding; rightPadding: dialog.rightPadding
        topPadding: Style.px(32, dialog.hostWindow)
        bottomPadding: Style.px(24, dialog.hostWindow)
    }

    onAboutToShow: {
        returnFocus = hostWindow ? hostWindow.activeFocusItem : null
        previousModal = PopupFocus.topModal(hostWindow)
        fallbackFocus = previousModal ? previousModal.fallbackFocus : returnFocus
        lastModalFocus = null
    }

    footer: DialogButtonBox {
        visible: count > 0
        standardButtons: dialog.standardButtons
        spacing: Style.px(12, dialog.hostWindow)
        padding: Style.px(32, dialog.hostWindow)
        topPadding: 0
        bottomPadding: Style.px(32, dialog.hostWindow)
        background: Item { }
        delegate: ConsoleButton {
            Keys.onRightPressed: PopupFocus.stepWithin(dialog, true)
            Keys.onLeftPressed: PopupFocus.stepWithin(dialog, false)
        }
    }
    onOpened: {
        if (footer && typeof footer.standardButton === "function") {
            var button = footer.standardButton(Dialog.No) || footer.standardButton(Dialog.Cancel) || footer.standardButton(Dialog.Close) || footer.standardButton(Dialog.Ok)
            if (button) button.forceActiveFocus(Qt.TabFocusReason)
            // The Basic style can still have the previous ListView offset
            // after focus moves. Make the first click hit the visible button.
            var actions = footer.contentItem
            if (actions && typeof actions.forceLayout === "function") actions.forceLayout()
        }
    }

    onVisibleChanged: PopupFocus.setDialogVisible(dialog, visible)
    // Track modal focus in every launcher window, including standalone editors.
    property Connections focusGuard: Connections {
        target: dialog.visible ? dialog.hostWindow : null
        function onActiveFocusItemChanged() { Qt.callLater(dialog.guardFocus) }
    }
    function guardFocus() {
        if (visible && hostWindow) PopupFocus.keepModalFocus(hostWindow, overlayItem)
    }
    Component.onDestruction: PopupFocus.setDialogVisible(dialog, false)

    onClosed: {
        const window = hostWindow, overlay = overlayItem
        const target = returnFocus, fallback = fallbackFocus, previous = previousModal
        returnFocus = null
        fallbackFocus = null
        previousModal = null
        lastModalFocus = null
        Qt.callLater(function() { PopupFocus.restore(window, overlay, target, fallback, previous, dialog) })
    }
}
