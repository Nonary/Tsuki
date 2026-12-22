.pragma library

var visibleDialogs = []
var restoring = false

function setDialogVisible(dialog, visible) {
    var index = visibleDialogs.indexOf(dialog)
    if (visible === (index >= 0)) return
    if (visible) visibleDialogs.push(dialog)
    else visibleDialogs.splice(index, 1)
    var window = dialog.hostWindow
    if (dialog.modal && window && typeof window.trackLauncherDialog === "function") window.trackLauncherDialog(visible)
}

function topModal(window) {
    for (var i = visibleDialogs.length - 1; i >= 0; --i) {
        var dialog = visibleDialogs[i]
        if (dialog && dialog.hostWindow === window && dialog.visible && dialog.modal) return dialog
    }
    return null
}

function contains(root, item) {
    for (; item; item = item.parent)
        if (item === root) return true
    return false
}

function live(item, window) {
    return item && item.visible && item.enabled && contains(window.contentItem, item)
}

function keepModalFocus(window, overlay) {
    var top = topModal(window)
    if (restoring || !top || !top.opened || !top.contentItem) return
    var root = top.contentItem.parent
    var item = window.activeFocusItem
    if (contains(root, item)) {
        if (item !== root) top.lastModalFocus = item
        return
    }
    // A ComboBox in the dialog can own a popup in the same overlay.
    if (overlay && root && root.parent === overlay) {
        var stack = overlay.children, index = stack.indexOf(root)
        for (var i = 0; i < stack.length; ++i) {
            var sibling = stack[i]
            if ((sibling.z > root.z || (sibling.z === root.z && i > index)) && contains(sibling, item)) return
        }
    }
    restoring = true
    try {
        var last = top.lastModalFocus
        if (last && last.visible && last.enabled && contains(root, last)) last.forceActiveFocus()
        else top.forceActiveFocus()
    } finally {
        restoring = false
    }
}

function restore(window, overlay, target, fallback, previousModal, closedDialog) {
    if (!window || (closedDialog && closedDialog.visible)) return
    var top = topModal(window)
    if (top) {
        var root = top.contentItem && top.contentItem.parent
        if (top === previousModal && target && target.visible && target.enabled && contains(root, target))
            target.forceActiveFocus()
        else keepModalFocus(window, overlay)
    } else if (live(target, window)) {
        target.forceActiveFocus()
    } else if (live(fallback, window)) {
        fallback.forceActiveFocus()
    } else if (typeof window.focusPage === "function") {
        window.focusPage()
    }
}

// Cycle only through the active dialog, not the underlying route. Qt's
// nextItemInFocusChain can include page controls on some styles.
function stepWithin(dialog, forward) {
    var root = dialog.contentItem && dialog.contentItem.parent
    var start = dialog.hostWindow.activeFocusItem
    if (!root || !start || !contains(root, start)) return false
    var next = start.nextItemInFocusChain(forward)
    while (next && next !== start) {
        if (contains(root, next)) {
            next.forceActiveFocus(forward ? Qt.TabFocusReason : Qt.BacktabFocusReason)
            return true
        }
        next = next.nextItemInFocusChain(forward)
    }
    return true
}
