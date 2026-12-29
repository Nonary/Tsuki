import QtQuick
import Streaming.Ui 1.0 as Ui
import "ConsoleStyle.js" as Style

Ui.SearchField {
    theme: TsukiTheme
    clearOnEscape: false
    id: search
    property bool showShortcut: true
    implicitHeight: Math.max(38, Style.px(50, Window.window))
    placeholderTextColor: TsukiTheme.caption
    font.pixelSize: Style.typePx(19, Window.window)
    leftPadding: glyph.x + glyph.width + Style.px(10, Window.window)
    rightPadding: length ? height : shortcut.visible ? shortcut.width + Style.px(20, Window.window) : 8
    maximumLength: 128
    MaterialIcon {
        id: glyph
        x: Style.px(14, search.Window.window)
        anchors.verticalCenter: parent.verticalCenter
        size: Style.px(24, search.Window.window)
        name: "search"; color: search.activeFocus ? TsukiTheme.accent : TsukiTheme.caption
    }
    ConsoleText {
        id: shortcut
        visible: search.showShortcut && !search.text && !search.activeFocus && search.width > Style.px(325, search.Window.window)
        anchors.right: parent.right; anchors.rightMargin: Style.px(14, search.Window.window)
        anchors.verticalCenter: parent.verticalCenter
        role: "caption"; text: "Ctrl+F"
    }
}
