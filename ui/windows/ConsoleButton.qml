import QtQuick
import Moonlight.Ui 1.0 as Ui
import QtQuick.Controls
import "ConsoleStyle.js" as Style

Ui.Button {
    theme: TsukiTheme
    id: control
    property var settingsNavigation: null
    readonly property bool settingsAction: true
    readonly property string settingsLabel: text
    readonly property string settingsHelp: ToolTip.text
    function activateSetting() { clicked() }
    Keys.onPressed: function(event) { event.accepted = settingsNavigation ? settingsNavigation.handleRowKey(control, event) : false }
    property string iconName: ""
    property int textAlignment: Text.AlignHCenter
    focusVisible: activeFocus && !LauncherNavigation.pointer
    ink: TsukiTheme.buttonInk(control)
    implicitHeight: Math.max(Style.px(52, Window.window), contentItem.implicitHeight + topPadding + bottomPadding)
    implicitWidth: contentItem.implicitWidth + leftPadding + rightPadding
    leftPadding: Style.px(primary ? 20 : 16, Window.window)
    rightPadding: leftPadding
    topPadding: 0
    bottomPadding: 0
    topInset: 0; bottomInset: 0; leftInset: 0; rightInset: 0
    font.family: TsukiTheme.headingFace
    font.pixelSize: Style.typePx(20, Window.window)
    font.weight: primary ? Font.DemiBold : Font.Normal
    activeFocusOnTab: true
    hoverEnabled: true
    contentItem: Item {
        id: body
        readonly property int lead: control.iconName ? Style.px(36, control.Window.window) : 0
        implicitWidth: lead + label.implicitWidth
        implicitHeight: Math.max(label.implicitHeight, lead ? Style.px(25, control.Window.window) : 0)
        Loader {
            active: !!control.iconName
            anchors.verticalCenter: parent.verticalCenter
            x: control.textAlignment === Text.AlignLeft ? 0 : Math.max(0, (parent.width - parent.implicitWidth) / 2)
            sourceComponent: control.iconName === "play" ? playIcon : namedIcon
        }
        Component {
            id: playIcon
            Canvas {
                implicitWidth: Style.px(24, control.Window.window)
                implicitHeight: implicitWidth
                readonly property color ink: control.ink
                onInkChanged: requestPaint()
                onPaint: {
                    const c = getContext("2d")
                    c.reset()
                    c.fillStyle = ink
                    c.beginPath()
                    c.moveTo(0.2 * width, 0.08 * height)
                    c.lineTo(0.9 * width, 0.5 * height)
                    c.lineTo(0.2 * width, 0.92 * height)
                    c.fill()
                }
            }
        }
        Component {
            id: namedIcon
            MaterialIcon {
                name: control.iconName
                size: Style.px(25, control.Window.window)
                color: control.ink
            }
        }
        Text {
            id: label
            x: body.lead
            width: Math.max(0, body.width - x); height: body.height
            text: control.text; textFormat: Text.PlainText
            font: control.font
            renderType: Text.NativeRendering
            color: control.ink
            horizontalAlignment: control.textAlignment
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
    }
    function activateFromKey() {
        if (settingsNavigation) settingsNavigation.activateRow(control)
        else clicked()
    }
}
