import QtQuick
import Streaming.Ui 1.0 as Ui

Ui.Label {
    theme: TsukiTheme
    font.family: role === "heading" || role === "title" ? theme.headingFace : theme.face
}
