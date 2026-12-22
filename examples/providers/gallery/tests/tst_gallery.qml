import QtQuick
import QtTest
import ".." as Gallery

TestCase {
    name: "Gallery"
    when: windowShown
    Component { id: fixture; Gallery.Main {} }
    property var app
    function init() {
        failOnWarning(/.*/)
        app = createTemporaryObject(fixture, this)
        verify(app)
        app.requestActivate()
        tryCompare(app, "active", true)
        tryVerify(() => app.smokeShelf())
    }
    function item(name) {
        function find(node) {
            for (const child of node.children) {
                if (child.objectName === name) return child
                const nested = find(child)
                if (nested) return nested
            }
            return null
        }
        const result = findChild(app, name) || find(app.contentItem)
        verify(!!result, name)
        return result
    }
    function pad(button) {
        const key = app.routePadButton("standard", button)
        if (key) keyClick(key)
    }
    function test_all_pages_render_at_desktop_and_handheld_sizes() {
        for (const [w, h] of [[1160, 820], [960, 540], [360, 540]]) {
            app.width = w
            app.height = h
            for (const light of [false, true]) {
                app.light = light
                for (let i = 0; i < app.sections.length; ++i) {
                    app.section = i
                    waitForRendering(app.contentItem)
                    verify(app.smokeShelf())
                    const frame = grabImage(app.contentItem)
                    compare(frame.width, w)
                    compare(frame.height, h)
                }
            }
        }
    }
    function test_edit_then_change_theme_and_reset() {
        mouseClick(item("section6"))
        compare(app.section, 6)
        const form = item("demoSettings")
        const controls = form.controls()
        controls[0].forceActiveFocus()
        pad("south")
        pad("down")
        pad("right")
        pad("down")
        pad("right")
        compare(form.overrides(), {enabled: false, direction: "Darker", strength: 6})
        const picker = item("themePicker")
        mouseClick(picker, picker.width * 0.75, picker.height / 2)
        verify(app.light)
        compare(form.controls()[0], controls[0])
        compare(form.overrides(), {enabled: false, direction: "Darker", strength: 6})
        verify(item("save").enabled)
        mouseClick(item("save"))
        verify(!form.dirty)
        verify(item("toast").visible)
        mouseClick(item("reset"))
        compare(form.overrides(), {})
        compare(controls[0].currentIndex, 1)
        compare(controls[1].text, "Lighter")
        compare(controls[2].value, 5)
    }
    function test_compact_navigation_and_focus() {
        app.width = 380
        app.height = 480
        tryCompare(item("currentPage"), "visible", true)
        mouseClick(item("currentPage"))
        compare(app.section, 1)
        pad("l")
        compare(item("currentPage").text, "Controls")
        pad("l")
        compare(item("currentPage").text, "Plugin settings")
        waitForRendering(app.contentItem)
        item("reset").forceActiveFocus()
        tryVerify(() => {
            const button = item("reset")
            const pos = button.mapToItem(app.contentItem, 0, 0)
            return pos.y >= 0 && pos.y + button.height <= app.height
        })
        pad("r")
        compare(app.section, 0)
    }
    function test_combo_press_keeps_popup_open_and_cancel_restores_value() {
        app.section = 1
        const picker = item("preset")
        picker.forceActiveFocus()
        pad("south")
        tryCompare(picker.popup, "opened", true)
        pad("down")
        compare(picker.highlightedIndex, 1)
        pad("east")
        tryCompare(picker.popup, "visible", false)
        compare(picker.currentIndex, 0)
        pad("south")
        tryCompare(picker.popup, "opened", true)
        pad("down")
        pad("south")
        tryCompare(picker.popup, "visible", false)
        compare(picker.currentIndex, 1)
    }
    function test_range_handles_move_independently() {
        app.section = 5
        const range = item("refreshRange")
        range.first.handle.forceActiveFocus()
        pad("right")
        compare(range.first.value, 49)
        compare(range.second.value, 120)
        app.light = true
        range.second.handle.forceActiveFocus()
        pad("left")
        compare(range.first.value, 49)
        compare(range.second.value, 119)
    }
    function test_cancel_and_confirm() {
        app.section = 3
        const open = item("openConfirm")
        const dialog = item("confirmation")
        const loading = item("loading")
        mouseClick(loading)
        verify(!loading.checked)
        mouseClick(open)
        tryCompare(dialog, "opened", true)
        compare(app.activeFocusItem.text, "Cancel")
        pad("r")
        compare(app.section, 3)
        pad("east")
        tryCompare(dialog, "visible", false)
        verify(!loading.checked)
        mouseClick(open)
        tryCompare(dialog, "opened", true)
        pad("right")
        pad("south")
        tryCompare(dialog, "visible", false)
        verify(loading.checked)
    }
    function test_library_fallback_and_selection() {
        app.section = 4
        waitForRendering(app.contentItem)
        const first = item("game0"), last = item("game3")
        verify(first.coverReady && first.selected)
        verify(!last.coverReady)
        mouseClick(last)
        verify(last.selected && !first.selected)
        compare(last.text, "Desktop")
    }
}
