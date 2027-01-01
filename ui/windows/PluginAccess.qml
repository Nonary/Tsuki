import QtQuick
import Streaming.Ui 1.0 as Ui

// Describe the SDK's operation contract, never a publisher-supplied claim.
PluginCopy {
    required property var plugin
    visible: !!plugin
    role: "secondary"
    text: Ui.PluginPermissions.access(plugin?.contract)
}
