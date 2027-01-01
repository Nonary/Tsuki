import QtQuick
import QtQuick.Controls
import "ConsoleStyle.js" as Style

ConsoleButton {
    id: tile
    required property string hostStatus
    property int landscapeIndex: 0
    readonly property bool online: hostStatus === "paired"
    readonly property string statusText: hostStatus === "checking" ? qsTr("Checking…") :
        hostStatus === "unavailable" ? qsTr("Offline") : hostStatus === "unsupported" ? qsTr("Incompatible host") :
        hostStatus === "unverified" ? qsTr("Unverified") : online ? qsTr("Online") : qsTr("Pairing required")
    readonly property color statusColor: online ? TsukiTheme.success : hostStatus === "unavailable" ||
        hostStatus === "checking" ? TsukiTheme.caption : TsukiTheme.warning
    signal activateRequested()
    signal optionsRequested()
    signal removeRequested()
    implicitHeight: Style.px(170, Window.window)
    focusPolicy: Qt.TabFocus
    leftPadding: Math.min(Style.px(24, Window.window), Math.round(width * 0.08))
    rightPadding: leftPadding
    topPadding: Math.round(height * 0.13)
    bottomPadding: topPadding
    Accessible.name: text
    Accessible.description: statusText
    Accessible.selected: selected
    Accessible.onPressAction: activateRequested()
    ToolTip.visible: hovered && (caption.truncated)
    ToolTip.text: Style.plainTooltip(text)
    ToolTip.delay: 450

    contentItem: Item {
        Item {
            id: labels
            width: parent.width
            height: parent.height
            anchors.bottom: parent.bottom
            ConsoleText {
                id: caption
                width: parent.width
                y: parent.height - height
                text: tile.text; role: "heading"; font.weight: Font.DemiBold
                color: tile.selected ? TsukiTheme.selectedInk : TsukiTheme.text
                font.pixelSize: Style.typePx(22, tile.Window.window)
                textFormat: Text.PlainText; elide: Text.ElideRight
            }
            Row {
                id: status
                width: parent.width
                y: 0
                spacing: Style.px(9, tile.Window.window)
                Rectangle {
                    id: dot
                    width: Style.px(9, tile.Window.window); height: width; radius: width / 2
                    anchors.verticalCenter: parent.verticalCenter
                    color: tile.statusColor
                }
                ConsoleText {
                    id: detail
                    role: "caption"
                    color: tile.selected ? TsukiTheme.selectedCaption : TsukiTheme.caption
                    text: tile.statusText
                    width: parent.width - dot.width - parent.spacing
                    elide: Text.ElideRight
                }
            }
        }
    }
    background: PcFrame {
        landscapeIndex: tile.landscapeIndex
        selected: tile.selected
        hovered: tile.hovered
        pressed: tile.down
        focused: tile.focusVisible
    }
    Keys.onReturnPressed: event => { if (!event.isAutoRepeat) activateRequested() }
    Keys.onEnterPressed: event => { if (!event.isAutoRepeat) activateRequested() }
    Keys.onSpacePressed: event => { if (!event.isAutoRepeat) activateRequested() }
    Keys.onMenuPressed: optionsRequested()
    Keys.onDeletePressed: removeRequested()
    onPressAndHold: optionsRequested()
    onDoubleClicked: activateRequested()
    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: tile.optionsRequested()
    }
}
