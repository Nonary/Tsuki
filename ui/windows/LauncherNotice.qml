import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "ConsoleStyle.js" as Style

// Keep the page stable even when the backend sends a multi-line diagnostic.
// The complete, plain-text message stays reachable without a hover gesture.
Washi {
    id: notice
    required property string message
    property bool busy: false
    readonly property bool focusWithin: details.activeFocus || dismiss.activeFocus
    readonly property string actionText: details.activeFocus ? details.text : dismiss.text
    function focusDismiss() {
        if (dismiss.visible && dismiss.enabled) dismiss.forceActiveFocus();
    }
    function confirm() {
        if (details.activeFocus) details.clicked();
        else if (dismiss.activeFocus) dismiss.clicked();
    }
    signal dismissed()
    objectName: "launcherNotice"
    implicitHeight: Style.px(54, Window.window)
    InkLine { anchors.bottom: parent.bottom; width: parent.width; gold: true; height: 3 }
    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Style.gutter(notice.Window.window)
        anchors.rightMargin: anchors.leftMargin
        spacing: Style.px(12, notice.Window.window)
        MaterialIcon { name: "info"; size: Style.px(24, notice.Window.window); color: TsukiTheme.accent }
        ConsoleText {
            id: summary
            Layout.fillWidth: true
            text: notice.message.replace(/\s+/g, " ")
            textFormat: Text.PlainText
            role: "secondary"
            elide: Text.ElideRight
        }
        ConsoleButton {
            id: details
            objectName: "noticeDetails"
            Keys.onRightPressed: dismiss.forceActiveFocus()
            visible: !notice.busy && (summary.truncated || notice.message.includes("\n"))
            text: qsTr("Details")
            textOnly: true
            font.pixelSize: Style.typeSize("secondary", notice.Window.window)
            onClicked: detail.open()
        }
        ConsoleButton {
            id: dismiss
            objectName: "dismissNotice"
            Keys.onLeftPressed: if (details.visible) details.forceActiveFocus()
            visible: !notice.busy
            text: qsTr("Dismiss")
            textOnly: true
            font.pixelSize: Style.typeSize("secondary", notice.Window.window)
            onClicked: notice.dismissed()
        }
    }
    NavigableDialog {
        id: detail
        objectName: "noticeDialog"
        title: qsTr("Details")
        width: Math.min(Style.px(820, hostWindow), hostWindow.width - 40)
        standardButtons: Dialog.Close
        contentItem: Flickable {
            id: scroll
            implicitHeight: Math.min(fullText.implicitHeight, detail.hostWindow.height * 0.48)
            contentWidth: width; contentHeight: fullText.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            ScrollBar.vertical: ScrollBar {}
            ConsoleText {
                id: fullText
                width: scroll.width - Style.px(20, notice.Window.window)
                text: notice.message; textFormat: Text.PlainText
                wrapMode: Text.Wrap
            }
        }
        function scrollBy(delta) {
            scroll.contentY = Math.min(Math.max(0, scroll.contentHeight - scroll.height), Math.max(0, scroll.contentY + delta * scroll.height * 0.8));
        }
        function handlePadAction(action) {
            if (action !== "up" && action !== "down") return false;
            scrollBy(action === "up" ? -1 : 1);
            return true;
        }
        onOpened: scroll.contentY = 0
        Shortcut { sequence: "Up"; enabled: detail.opened; onActivated: detail.scrollBy(-1) }
        Shortcut { sequence: "Down"; enabled: detail.opened; onActivated: detail.scrollBy(1) }
    }
}
