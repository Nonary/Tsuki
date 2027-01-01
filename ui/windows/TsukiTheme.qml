pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Streaming.Ui 1.0 as Ui
import "ConsoleStyle.js" as Style

Ui.Theme {
    id: skin

    canvas:     "#0b1120"
    surface:    "#131e32"
    raised:     "#23324b"
    hover:      "#354565"
    line:       "#526887"
    text:       "#edf6ff"
    muted:      "#b3c4de"
    caption:    "#a2b7d4"
    disabled:   "#879bb7"
    accent:     "#aceaff"
    accentText: "#102137"
    focus: accent
    success:    "#4cc38a"
    warning:    "#efb75c"
    error:      "#ff838e"
    readonly property color panel:     "#182439"
    readonly property color selection: "#293c57"
    readonly property color outline:   "#24ffffff"
    readonly property color rule:      outline
    readonly property color field:     "#0e182a"
    readonly property color sidebar:   "#111c30"
    readonly property color toolbar:   panel
    readonly property color pressed: "#3f5878"
    readonly property color card: "#db182439"
    readonly property color cardHover: selection
    readonly property color selectedCard: "#dbf5ff"
    readonly property color selectedInk: "#0b1b30"
    readonly property color selectedCaption: "#355571"
    face: "Inter"
    headingFace: face
    readonly property string displayFace: face
    radius: 10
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
