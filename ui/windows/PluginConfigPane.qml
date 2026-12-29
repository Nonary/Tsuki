import QtQuick
import Streaming.Ui 1.0 as Ui

// Both Tsuki editors use their own focus order around the same portable form.
Ui.SettingsForm {
    required property var editor
    theme: TsukiTheme
    px: size => editor.px(size)
    // Leave room for both arrows on a short choice in the compact editor.
    choiceWidth: Math.max(96, Math.min(width * 0.68, Math.max(184, editor.width * 0.32)))
    onNavigate: direction => editor.stepFocus(direction)
    onAccepted: editor.focusPrimary()
}
