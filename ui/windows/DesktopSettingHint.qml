import QtQuick 2.12
import QtQuick.Controls 2.5

Item {
    id: hint
    property Item row
    readonly property Item helpButton: visible && hasMore ? more : null
    readonly property bool unavailable: !!row && (!row.enabled || !!row.editor && !row.editor.enabled)
    readonly property string fullText: row && row.settingsHelp || ""
    readonly property bool hasMore: fullText.length > 0 &&
        (fullText.indexOf("\n\n") >= 0 || summary.truncated)
    readonly property bool fitsBeside: summary.lineCount === 1 && summary.contentWidth + more.width + 12 < width
    implicitHeight: summary.implicitHeight + (more.visible && !fitsBeside ? more.height : 0)
    Text {
        id: summary
        objectName: "inlineSettingSummary"
        anchors.left: parent.left
        anchors.right: parent.right
        text: hint.unavailable && !hint.fullText ? qsTr("Unavailable with the current settings or device.") :
              (hint.unavailable ? qsTr("Unavailable") + " · " : "") + hint.fullText.split("\n\n")[0]
        font.family: TsukiTheme.face
        font.pixelSize: 14
        color: hint.unavailable ? TsukiTheme.caption : TsukiTheme.muted
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
    }
    ToolButton {
        id: more
        objectName: "inlineMoreHelp"
        visible: hint.hasMore
        x: hint.fitsBeside ? Math.ceil(summary.contentWidth) + 8 : 0
        y: hint.fitsBeside ? (summary.height - height) / 2 : summary.height
        hoverEnabled: true
        height: 28
        leftPadding: 6
        rightPadding: 6
        topPadding: 0
        bottomPadding: 0
        text: qsTr("More help")
        font.pixelSize: 14
        activeFocusOnTab: true
        Keys.onTabPressed: function(event) { hint.row.settingsNavigation.tabInForm(more, !!(event.modifiers & Qt.ShiftModifier)) }
        Keys.onBacktabPressed: hint.row.settingsNavigation.tabInForm(more, true)
        Keys.onReturnPressed: clicked()
        Keys.onEnterPressed: clicked()
        Accessible.name: qsTr("More help for %1").arg(hint.row ? hint.row.settingsLabel : "")
        font.underline: hovered || activeFocus
        background: Rectangle {
            color: more.hovered ? TsukiTheme.raised : "transparent"
            radius: 3
            ConsoleFocus { focused: more.activeFocus }
        }
        contentItem: Text { text: more.text; font: more.font; color: TsukiTheme.accent; verticalAlignment: Text.AlignVCenter }
        onClicked: hint.row.settingsNavigation.showHelp(hint.row)
    }
}
