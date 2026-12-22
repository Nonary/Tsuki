import QtQuick 2.9

Washi {
    id: card
    objectName: "launchWarningBanner"
    property string message
    property real uiScale: 1

    readonly property int inset: Math.round(18 * uiScale)
    visible: message.length > 0
    height: visible ? Math.max(badge.height, copy.implicitHeight) + 2 * inset : 0
    InkFrame { anchors.fill: parent; gold: true; weight: 4 }
    Item {
        id: badge
        anchors.left: parent.left
        anchors.leftMargin: card.inset
        anchors.top: parent.top
        anchors.topMargin: card.inset
        width: Math.round(32 * card.uiScale)
        height: width
        Text {
            anchors.centerIn: parent
            text: "!"
            color: TsukiTheme.warning
            font.pixelSize: Math.round(22 * card.uiScale)
            font.bold: true
            Accessible.ignored: true
        }
    }

    Text {
        id: copy
        objectName: "launchWarningText"
        anchors.left: badge.right
        anchors.right: parent.right
        anchors.leftMargin: Math.round(14 * card.uiScale)
        anchors.rightMargin: card.inset
        anchors.verticalCenter: parent.verticalCenter
        text: card.message
        textFormat: Text.PlainText
        color: TsukiTheme.text
        font.pixelSize: Math.round(24 * card.uiScale)
        font.weight: Font.DemiBold
        wrapMode: Text.Wrap
        Accessible.role: Accessible.AlertMessage
        Accessible.name: text
    }
}
