import QtQuick
import "Moonlight/Ui" as Ui

Ui.Label {
    theme: TsukiTheme
    font.family: role === "heading" || role === "title" ? theme.headingFace : theme.face
}
