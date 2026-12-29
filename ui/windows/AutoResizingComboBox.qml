import QtQuick
import Streaming.Ui 1.0 as Ui
import QtQuick.Controls 2.5
import QtQuick.Window 2.2
import "ConsoleStyle.js" as Style


// https://stackoverflow.com/questions/45029968/how-do-i-set-the-combobox-width-to-fit-the-largest-item
Ui.ComboBox {
    theme: TsukiTheme
    id: control
    property var settingsRowHost: null
    readonly property bool desktop: !!settingsRowHost && settingsRowHost.desktop === true
    Accessible.name: settingsRowHost ? settingsRowHost.settingsLabel : ""
    Accessible.description: settingsRowHost ? settingsRowHost.settingsHelp : ""
    property bool previousNavigationMode: false
    function openSettingsEditor(row) { forceActiveFocus(); popup.open() }
    implicitHeight: desktop ? 38 : Style.px(48, Window.window)
    displayText: settingsRowHost ? currentText.replace(/\s*\(Recommended\)/, "") : currentText
    leftPadding: Style.px(16, Window.window)
    rightPadding: Style.px(40, Window.window)
    topPadding: 0; bottomPadding: 0
    font.family: TsukiTheme.face
    font.pixelSize: Style.typeSize("body", Window.window)
    hoverEnabled: true
    background: InkField {
        focused: control.activeFocus
        hovered: control.hovered
    }
    contentItem: ConsoleText { font.pixelSize: control.desktop ? 15 : Style.typeSize("body", control.Window.window); text: control.displayText; horizontalAlignment: control.settingsRowHost && !control.desktop ? Text.AlignRight : Text.AlignLeft; verticalAlignment: Text.AlignVCenter; leftPadding: control.desktop ? 4 : 0; elide: Text.ElideRight; color: control.enabled ? TsukiTheme.text : TsukiTheme.disabled }
    indicator: Item {
        x: control.width - width - (Style.px(16, control.Window.window))
        y: Math.round((control.height-height)/2)
        width: Style.px(12, control.Window.window)
        height: Style.px(8, control.Window.window)
        Canvas {
            anchors.fill: parent
            readonly property color ink: TsukiTheme.accent
            onPaint: { var c=getContext("2d"); c.reset(); c.strokeStyle=ink; c.lineWidth=2; c.beginPath(); c.moveTo(0,0); c.lineTo(width/2,height); c.lineTo(width,0); c.stroke() }
            onInkChanged: requestPaint()
            onWidthChanged: requestPaint()
        }
    }
    delegate: ItemDelegate {
        width: control.popup.width
        height: Style.px(48, control.Window.window)
        text: (control.currentIndex === index ? "✓  " : "    ") + control.textAt(index)
        highlighted: control.highlightedIndex === index
        contentItem: ConsoleText { text: parent.text; color: TsukiTheme.text; verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight }
        background: RowWash {
            focused: control.highlightedIndex === index
            hovered: parent.hovered
        }
    }
    property int textWidth
    property int popupTextWidth
    readonly property int desiredPopupWidth: leftPadding + popupTextWidth + rightPadding
    property int desiredWidth : leftPadding + textWidth + indicator.width + rightPadding
    property int maximumWidth : parent ? parent.width : desiredWidth

    implicitWidth: desiredWidth < maximumWidth ? desiredWidth : maximumWidth

    // Keep the menu opaque, including software-rendered Qt Quick previews.
    // The Material elevation layer can otherwise hide the menu background.
    popup.background: Washi {
        color: TsukiTheme.panel
        InkFrame { anchors.fill: parent; weight: 3 }
    }
    popup.width: Math.min(Math.max(control.width, control.desiredPopupWidth), control.Window.window ? control.Window.window.width - Style.px(32, control.Window.window) : control.desiredWidth)
    popup.leftMargin: Style.px(16, control.Window.window)
    popup.rightMargin: Style.px(16, control.Window.window)
    popup.x: settingsRowHost ? control.width - popup.width : 0
    popup.enter: Transition { }
    popup.exit: Transition { }

    TextMetrics {
        id: popupMetrics
    }

    TextMetrics {
        id: textMetrics
    }

    function recalculateWidth() {
        textMetrics.font = font
        popupMetrics.font = font
        textWidth = 0
        popupTextWidth = 0
        for (var i = 0; i < count; i++){
            textMetrics.text = textAt(i)
            popupMetrics.text = "\u2713  " + textAt(i)
            textWidth = Math.max(textMetrics.width, textWidth)
            popupTextWidth = Math.max(popupMetrics.width, popupTextWidth)
        }
    }

    // We call this every time the options change (and init)
    // so we can adjust the combo box width here too
    onFontChanged: Qt.callLater(recalculateWidth)
    onActivated: recalculateWidth()

    popup.onAboutToShow: {
        recalculateWidth()
        if (settingsRowHost && settingsRowHost.settingsNavigation)
            settingsRowHost.settingsNavigation.openPicker = control
        previousNavigationMode = LauncherNavigation.currentUiNavMode()
        // Switch to normal navigation for combo boxes
        LauncherNavigation.setUiNavMode(false)
    }

    popup.onAboutToHide: {
        LauncherNavigation.setUiNavMode(previousNavigationMode)
    }
    popup.onClosed: if (settingsRowHost && settingsRowHost.settingsNavigation)
        settingsRowHost.settingsNavigation.pickerClosed(control)

    Keys.onPressed: function(event) {
        event.accepted = false
        if (popup.visible && event.key !== Qt.Key_Up && event.key !== Qt.Key_Down &&
                event.key !== Qt.Key_Escape && event.key !== Qt.Key_Back) {
            event.accepted = true
            return
        }
        if (!popup.visible && settingsRowHost && settingsRowHost.settingsNavigation) {
            event.accepted = settingsRowHost.settingsNavigation.handleRowKey(settingsRowHost, event)
            return
        }
        if (!popup.visible &&
                (event.key === Qt.Key_Left || event.key === Qt.Key_Right)) {
            var next = Math.max(0, Math.min(count - 1, currentIndex + (event.key === Qt.Key_Left ? -1 : 1)))
            if (next !== currentIndex) { currentIndex = next; activated(currentIndex) }
            event.accepted = true
        }
    }
}
