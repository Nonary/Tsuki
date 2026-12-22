import QtQuick
import QtQuick.Layouts
import QtTest
import "../Moonlight/Ui" as Ui

Item {
    id: stage
    width: 640; height: 480
    Ui.Theme { id: night; reducedMotion: true }
    Ui.Theme {
        id: paper
        accent: "#344ffe"
        text: "#161626"
        radius: 0
        buttonBackground: Rectangle {
            objectName: "paperButton"
            readonly property var control: (parent as Ui.Decoration).control
            color: control.painted ? paper.accent : paper.text
        }
        sliderThumb: Rectangle { objectName: "paperThumb"; color: paper.accent }
        fieldBackground: Rectangle { objectName: "paperField"; color: "white" }
        panelBackground: Rectangle { objectName: "paperPanel"; color: "white" }
    }
    Component {
        id: formFixture
        Ui.SettingsForm {
            theme: night
            width: 390
        }
    }
    Component {
        id: inputFixture
        ColumnLayout {
            width: 380
            property alias check: check
            property alias toggle: toggle
            property alias first: first
            property alias second: second
            property alias choices: choices
            property alias steps: steps
            property alias segments: segments
            property alias search: search
            Ui.CheckBox { id: check; theme: night; text: "Option" }
            Ui.Switch { id: toggle; theme: night; text: "Toggle" }
            RowLayout {
                Ui.RadioButton { id: first; theme: night; text: "First"; checked: true }
                Ui.RadioButton { id: second; theme: night; text: "Second" }
            }
            Ui.Choice { id: choices; theme: night; choices: ["A", "B", "C"] }
            Ui.Stepper { id: steps; theme: night; from: -5; to: 5; stepSize: 5 }
            Ui.Segments { id: segments; theme: night; choices: ["A", "B", "C"] }
            Ui.SearchField { id: search; theme: night; objectName: "query" }
        }
    }
    Component {
        id: panelFixture
        Ui.Panel {
            id: panel
            theme: night
            contentItem: Ui.Button { theme: panel.theme; text: "<b>Title</b>"; checkable: true }
        }
    }
    Component {
        id: summaryFixture
        Ui.Breakdown { theme: night; width: 320; segments: [] }
    }
    Component {
        id: stepSpy
        SignalSpy { signalName: "valueModified" }
    }
    Component {
        id: disclosureFixture
        Ui.Disclosure { theme: night; title: "Details" }
    }

    TestCase {
        name: "UiElements"
        when: windowShown
        function init() { failOnWarning(/.*/) }
        function snapshot() {
            return {
                id: "test.image", revision: "a".repeat(64),
                config: {active: true, mode: "A", amount: 0}, overridden: ["amount"],
                settings: [
                    {kind: "boolean", key: "active", label: "<b>Active</b>", default: true},
                    {kind: "choice", key: "mode", label: "Mode", choices: ["A", "<i>Wide</i>"], default: "A"},
                    {kind: "integer", key: "amount", label: "Amount", min: -1, max: 1, default: 0}
                ]
            }
        }
        function test_theme_change_preserves_input_state_and_focus() {
            const form = createTemporaryObject(formFixture, stage)
            const page = snapshot()
            form.load(page)
            compare(form.controls().length, 3)
            compare(form.firstControl, form.controls()[0])
            const [toggle, mode, slider] = form.controls()
            toggle.forceActiveFocus()
            keyClick(Qt.Key_Return)
            compare(form.draft.active, false)
            mode.forceActiveFocus()
            keyClick(Qt.Key_Left)
            compare(mode.contentItem.textFormat, Text.PlainText)
            compare(mode.text, "<i>Wide</i>")
            compare(form.draft.mode, mode.text)
            verify(form.dirty)
            form.theme = paper
            compare(form.controls()[1], mode)
            verify(mode.activeFocus)
            compare(mode.background.item.objectName, "paperButton")
            compare(slider.handle.item.objectName, "paperThumb")
            compare(form.original.revision, page.revision)
            compare(form.overrides(), {active: false, mode: "<i>Wide</i>", amount: 0})
            compare(page.config, {active: true, mode: "A", amount: 0})
            form.defaults()
            compare(form.overrides(), {})
            compare(mode.text, "A")
            compare(toggle.currentIndex, 1)
            form.theme = night
            verify(mode.activeFocus)
            verify(mode.background.item.objectName !== "paperButton")
            slider.forceActiveFocus()
            keyClick(Qt.Key_Right)
            keyClick(Qt.Key_Right)
            compare(form.overrides(), {amount: 1})
            keyClick(Qt.Key_Left)
            keyClick(Qt.Key_Left)
            keyClick(Qt.Key_Left)
            compare(form.overrides(), {amount: -1})
        }
        function test_bad_edits_reset_and_unknown_fields() {
            const form = createTemporaryObject(formFixture, stage)
            const page = snapshot()
            form.load(page)
            verify(!form.canSave)
            for (const bad of ["1", 0.5, 2, NaN, null]) form.edit("amount", bad)
            form.edit("active", 1)
            form.edit("mode", "other")
            form.edit("undeclared", "abc")
            compare(form.draft, page.config)
            compare(form.overrides(), {amount: 0})
            form.load(Object.assign({}, page, {invalid: true}))
            verify(form.canSave && !form.dirty)
            form.load({settings: [{key: "link", kind: "url", default: "example"}]})
            form.defaults()
            compare(form.controls().length, 0)
            compare(form.firstControl, null)
            verify(!form.supports({settings: [page.settings[0], page.settings[0]]}))
            verify(!form.supports({settings: [{key: "bad", kind: "choice", choices: "ABC", default: "B"}]}))
            verify(!form.supports({settings: [{key: "bad", kind: "integer", min: -3e9, max: 2, default: 1}]}))
            compare(form.overrides(), {})
            verify(!form.canSave)
        }
        function test_input_by_key_and_pointer() {
            const fields = createTemporaryObject(inputFixture, stage)
            waitForRendering(fields)
            fields.check.forceActiveFocus()
            keyClick(Qt.Key_Return)
            verify(fields.check.checked)
            keyClick(Qt.Key_Space)
            verify(!fields.check.checked)
            mouseClick(fields.toggle)
            verify(fields.toggle.checked)
            fields.toggle.forceActiveFocus()
            keyClick(Qt.Key_Enter)
            verify(!fields.toggle.checked)
            fields.second.forceActiveFocus()
            keyClick(Qt.Key_Return)
            verify(fields.second.checked && !fields.first.checked)
            fields.choices.forceActiveFocus()
            keyClick(Qt.Key_Left)
            compare(fields.choices.text, "C")
            keyClick(Qt.Key_Return)
            compare(fields.choices.text, "A")
            mouseClick(fields.choices)
            compare(fields.choices.text, "B")
            fields.choices.enabled = false
            mouseClick(fields.choices)
            compare(fields.choices.text, "B")
            fields.segments.select(1)
            keyClick(Qt.Key_Right)
            compare(fields.segments.currentIndex, 2)
            keyClick(Qt.Key_Right)
            compare(fields.segments.currentIndex, 2)
        }
        function test_stepper_emits_only_for_changes() {
            const steps = createTemporaryObject(inputFixture, stage).steps
            const spy = createTemporaryObject(stepSpy, stage, {target: steps})
            steps.forceActiveFocus()
            keyClick(Qt.Key_Right)
            compare(steps.value, 5)
            compare(spy.count, 1)
            keyClick(Qt.Key_Right)
            compare(spy.count, 1)
            keyClick(Qt.Key_Left)
            compare(steps.value, 0)
            compare(spy.count, 2)
            steps.from = 5
            steps.to = -5
            steps.value = 0
            steps.wrap = true
            keyClick(Qt.Key_Right)
            compare(steps.value, -5)
            keyClick(Qt.Key_Right)
            compare(steps.value, 5)
            compare(spy.count, 4)
        }
        function test_disclosure_reports_expansion_across_themes() {
            const group = createTemporaryObject(disclosureFixture, stage)
            const header = group.children[0]
            const state = header.Accessible
            header.forceActiveFocus()
            if ("expanded" in state) compare(state.expanded, false)
            else compare(state.description, "Collapsed")
            keyClick(Qt.Key_Right)
            group.theme = paper
            compare(group.expanded, true)
            if ("expanded" in state) compare(state.expanded, true)
            else compare(state.description, "Expanded")
            verify(header.activeFocus)
        }
        function test_search_clear_and_custom_background() {
            const search = createTemporaryObject(inputFixture, stage).search
            search.forceActiveFocus()
            keyClick(Qt.Key_A)
            compare(search.text, "a")
            search.theme = paper
            verify(search.activeFocus)
            compare(search.background.item.objectName, "paperField")
            keyClick(Qt.Key_Escape)
            compare(search.text, "")
            search.text = "pad"
            mouseClick(findChild(search, "queryClear"))
            compare(search.text, "")
            verify(search.activeFocus)
        }
        function test_independent_skins_and_plain_labels() {
            const one = createTemporaryObject(panelFixture, stage)
            const two = createTemporaryObject(panelFixture, stage, {theme: paper, y: 120})
            compare(two.background.item.objectName, "paperPanel")
            const button = two.contentItem
            compare(button.contentItem.textFormat, Text.PlainText)
            compare(button.contentItem.text, "<b>Title</b>")
            compare(button.background.item.color, paper.text)
            button.forceActiveFocus()
            keyClick(Qt.Key_Return)
            verify(button.checked)
            compare(button.background.item.color, paper.accent)
            verify(!one.contentItem.checked)
            compare(one.theme, night)
        }
        function test_breakdown_rejects_missing_or_negative_measurements() {
            const bar = createTemporaryObject(summaryFixture, stage)
            compare(bar.total, 0)
            bar.segments = [null, {label: "A", value: -1}, {label: "B", value: Infinity},
                            {label: "C", value: 0}, {label: "D", value: 0.5}]
            compare(bar.parts.length, 2)
            compare(bar.total, 0.5)
        }
    }
}
