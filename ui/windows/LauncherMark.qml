import QtQuick

Image {
    required property int size
    source: "assets/tsuki.svg"
    sourceSize: Qt.size(size, size)
    Accessible.ignored: true
}
