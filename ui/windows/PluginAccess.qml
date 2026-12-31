import QtQuick

// Describe the SDK's operation contract, never a publisher-supplied claim.
PluginCopy {
    required property var plugin
    visible: !!plugin
    role: "secondary"
    text: {
        switch (plugin?.contract) {
        case "post-process/luma-lut/1":
            return qsTr("Access: changes picture brightness using a fixed table. No plugin code runs.");
        case "controller/face-map/1":
            return qsTr("Access: remaps the four controller face buttons using a fixed table. No plugin code runs.");
        case "sandbox/video-filter/1":
            return qsTr("Access: processes video frames in a sandbox.");
        case "session-hooks/1":
            return qsTr("Access: runs during playback. Review the requested permissions before enabling it.");
        default:
            return qsTr("Access details unavailable. Check with the publisher before installing or enabling this plugin.");
        }
    }
}
