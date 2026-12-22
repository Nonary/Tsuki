pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Moonlight.Ui 1.0 as Ui
import "ConsoleStyle.js" as Style

Ui.Theme {
    id: skin

    canvas:     "#0b0d10"
    surface:    "#14171c"
    raised:     "#2a2f38"
    hover:      "#333944"
    line:       "#505a68"
    text:       "#f2f4f7"
    muted:      "#b4bac4"
    caption:    "#969da9"
    disabled:   "#858c98"
    accent:     "#ffffff"
    accentText: "#0b0d10"
    focus: accent
    success:    "#4cc38a"
    warning:    "#efb75c"
    error:      "#ff838e"
    readonly property color panel:     "#1b1f26"
    readonly property color selection: "#222831"
    readonly property color outline:   "#24ffffff"
    readonly property color rule:      outline
    readonly property color field:     "#101318"
    readonly property color sidebar:   "#21262e"
    readonly property color toolbar:   panel
    face: "Inter"
    headingFace: face
    readonly property string displayFace: face
    radius: 5
    textRenderType: Text.NativeRendering
    function typeSize(role, window) {
        return role === "key" ? Style.typePx(17, window) : Style.typeSize(role, window)
    }
    scaleFor: Style.windowScale
    thumbSize: 21
    function buttonInk(button) {
        if (!button.enabled) return disabled
        if (button.selected && button.textOnly) return text
        return button.painted ? accentText : button.bare ? muted : text
    }

    fieldBackground: Component {
        InkField {
            readonly property var editor: (parent as Ui.Decoration).control
            focused: editor.activeFocus
            hovered: editor.hovered
            invalid: editor.invalid
        }
    }
    buttonBackground: Component {
        Rectangle {
            id: background
            readonly property var button: (parent as Ui.Decoration).control
            readonly property bool marked: button.painted && button.enabled
            readonly property bool focused: button.activeFocus && !LauncherNavigation.pointer
            readonly property bool tab: button.selected && button.textOnly
            radius: skin.radius
            color: tab ? skin.panel : marked ? skin.accent : button.down ? skin.selection :
                   button.hovered && button.enabled ? skin.hover : skin.raised
            border.width: focused ? 2 : 0
            border.color: marked && !tab ? skin.canvas : skin.focus
            Rectangle {
                visible: background.tab
                anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width - 24; height: 2; color: skin.accent
            }
        }
    }
}
