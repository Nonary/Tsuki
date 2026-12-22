pragma Singleton
import QtQuick

QtObject {
    property string inputMethod: "keyboard"
    property string family: "standard"
    readonly property bool pointer: inputMethod === "mouse" || inputMethod === "touch"
    property bool tabMode: true
    function currentUiNavMode() { return tabMode }
    function setUiNavMode(value) { tabMode = value }

    function padAction(deviceFamily, position, swapped) {
        family = deviceFamily
        inputMethod = "controller"
        const faces = swapped ? {south: "back", east: "confirm", west: "done", north: "options"}
                              : {south: "confirm", east: "back", west: "options", north: "done"}
        return faces[position] || position
    }
    function label(action, swapped) {
        if (inputMethod !== "controller") {
            return ({confirm: qsTr("Enter"), back: qsTr("Esc"), options: qsTr("Menu"),
                     done: qsTr("Enter"), sections: qsTr("PgUp / PgDn")})[action] || ""
        }
        const buttons = ({playstation: ["×", "○", "□", "△", "L1 / R1"],
                          nintendo: ["B", "A", "Y", "X", "L / R"]})[family] || ["A", "B", "X", "Y", "LB / RB"]
        const index = ["confirm", "back", "options", "done", "sections"].indexOf(action)
        return index < 0 ? "" : buttons[swapped && index < 4 ? index ^ 1 : index]
    }
}
