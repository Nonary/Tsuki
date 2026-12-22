import QtQuick
import QtQuick.Layouts

// All catalog and backend strings are data, never Qt rich text.
ConsoleText {
    Layout.fillWidth: true
    Layout.minimumWidth: 0
    textFormat: Text.PlainText
    wrapMode: Text.Wrap
}
