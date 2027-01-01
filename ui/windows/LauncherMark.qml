import QtQuick

Image {
    required property int size
    source: "assets/tsuki.png"
    sourceSize: Qt.size(size, size)
    Accessible.ignored: true
}
