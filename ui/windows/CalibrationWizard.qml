import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

NavigableDialog {
    id: wizard
    property var bridge: null
    property var hosts: []
    property int requestedFps: 60
    property bool second: false
    property bool showHelp: false
    readonly property string testingEndpoint: visible && bridge ? bridge.endpoint : ""
    signal profileSaved(string endpoint)
    title: second ? qsTr("PyroWave · Decoder stress test") : qsTr("PyroWave · Connection and quality")
    standardButtons: Dialog.Cancel
    width: Math.min(hostWindow ? hostWindow.width - 24 : 960, 960)
    height: Math.min(hostWindow ? hostWindow.height - 24 : 640, 640)

    function openFor(onlineHosts, ep, fps) {
        if (!bridge || bridge.busy)
            return;
        hosts = onlineHosts;
        requestedFps = fps;
        pc.currentIndex = Math.max(0, hosts.findIndex(h => h.endpoint === ep));
        quality.currentIndex = 1;
        second = false;
        showHelp = false;
        configure();
        open();
    }
    function configure() {
        if (!bridge)
            return;
        const h = hosts[pc.currentIndex];
        bridge.configure(h ? h.endpoint : "", h ? h.identity : "", requestedFps, quality.currentIndex);
    }
    onAboutToHide: if (bridge) bridge.closeWizard()
    onOpened: if (pc.enabled) pc.forceActiveFocus()
    Connections {
        target: wizard.bridge
        function onProfileApplied(endpoint) {
            wizard.profileSaved(endpoint);
            wizard.close();
        }
    }
    // If the host is lost, the backend clears eligibility even though the
    // snapshot continues to show the user's selection until the dialog closes.
    contentItem: ScrollView {
        id: scroll
        clip: true
        contentWidth: availableWidth
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        ColumnLayout {
            width: scroll.availableWidth - 6
            spacing: 9
            RowLayout {
                visible: !wizard.second
                ConsoleText { text: qsTr("Paired PC") }
                InkComboBox {
                    id: pc
                    objectName: "calibrationHost"
                    Layout.fillWidth: true
                    model: wizard.hosts
                    textRole: "label"
                    enabled: wizard.hosts.length > 0
                    onActivated: wizard.configure()
                }
            }
            RowLayout {
                visible: !wizard.second
                ConsoleText { text: qsTr("Quality target") }
                InkComboBox {
                    id: quality
                    objectName: "calibrationTarget"
                    Layout.fillWidth: true
                    model: [qsTr("Minimum (half recommendation)"), qsTr("Recommended"), qsTr("Moderate (60% of link)"), qsTr("Maximum (full measured budget)")]
                    onActivated: wizard.configure()
                }
            }
            ConsoleText {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: wizard.hosts.length === 0 ? qsTr("No authenticated online PCs. Return to the PC chooser, pair or wait for the next status check, and try again.")
                      : wizard.requestedFps > 500 ? qsTr("Requested: %1 FPS. Frame-shaped testing supports up to 500 FPS.").arg(wizard.requestedFps)
                      : qsTr("Requested: %1 FPS. Use an idle PC and preferably wired Ethernet.").arg(wizard.requestedFps)
            }
            ConsoleText {
                Layout.fillWidth: true
                visible: Boolean(wizard.bridge?.budget?.rate)
                wrapMode: Text.WordWrap
                text: {
                    const b = wizard.bridge?.budget;
                    return !b?.rate ? "" : qsTr("Passed %1 Mbps (%2/%3 packets). Usable %4 vs. target %5 Mbps including overhead. Packet pace %6 Mbps.")
                        .arg(b.rate / 1000).arg(b.received).arg(b.expected)
                        .arg(b.usable / 1000).arg(b.target / 1000).arg(b.pace);
                }
            }
            ConsoleText {
                Layout.fillWidth: true
                visible: text.length > 0
                wrapMode: Text.WordWrap
                text: wizard.bridge?.stopping ? qsTr("Stopping…") : (wizard.bridge?.message || "")
            }
            RowLayout {
                Layout.fillWidth: true
                ConsoleButton {
                    id: runTest
                    objectName: "calibrationRun"
                    text: wizard.bridge?.busy ? qsTr("Stop") : !wizard.second ? qsTr("Test bandwidth") : qsTr("Test decoder again")
                    enabled: wizard.bridge && (wizard.bridge.busy ? !wizard.bridge.stopping : wizard.second ? wizard.bridge.bandwidthReady : wizard.bridge.canProbe)
                    onClicked: {
                        if (wizard.bridge.busy)
                            wizard.bridge.stop();
                        else if (wizard.second)
                            wizard.bridge.testDecoder();
                        else
                            wizard.bridge.testBandwidth();
                    }
                }
                ConsoleButton {
                    id: next
                    objectName: "calibrationNext"
                    text: wizard.second ? qsTr("Back") : qsTr("Next")
                    enabled: wizard.bridge && !wizard.bridge.busy && (wizard.second || wizard.bridge.bandwidthReady)
                    onClicked: {
                        if (wizard.second) {
                            wizard.bridge.back();
                            wizard.second = false;
                            wizard.showHelp = false;
                            pc.forceActiveFocus();
                        } else if (wizard.bridge.testDecoder()) {
                            wizard.second = true;
                            runTest.forceActiveFocus();
                        }
                    }
                }
                ConsoleButton {
                    visible: wizard.second
                    text: qsTr("About results")
                    onClicked: wizard.showHelp = !wizard.showHelp
                }
            }
            ConsoleText {
                Layout.fillWidth: true
                visible: wizard.second && wizard.showHelp
                wrapMode: Text.WordWrap
                text: qsTr("The 99th-percentile local decode and readback time uses a generated PyroWave workload. Any display: within 60% of a frame; Needs VRR: within 80%; VRR · Smooth: within a frame; Can't keep up: slower, still selectable. The test does not measure host encode, presentation or scanout. Select a measured cell to save it; Cancel leaves the profile unchanged.")
            }
            GridLayout {
                id: matrix
                objectName: "calibrationMatrix"
                Layout.fillWidth: true
                visible: wizard.second
                columns: 5
                columnSpacing: 4
                rowSpacing: 4
                function label(cell) {
                    switch (cell?.state) {
                    case "testing": return qsTr("Testing…");
                    case "hdr": return qsTr("No active HDR display");
                    case "host": return qsTr("Host unsupported");
                    case "budget": return qsTr("Budget too low");
                    case "decoder": return qsTr("Decoder test failed");
                    case "measured":
                        return qsTr("%1 Mbps\n%2%3").arg(cell.wire / 1000)
                            .arg([qsTr("Any display"), qsTr("Needs VRR"), qsTr("VRR · Smooth"), qsTr("Can't keep up")][cell.tier])
                            .arg(["", qsTr("\nReduced quality"), qsTr("\nLow quality")][cell.quality]);
                    default: return qsTr("Untested");
                    }
                }
                Repeater {
                    model: ["", qsTr("4:4:4 HDR 10-bit"), qsTr("4:4:4 SDR 8-bit"), qsTr("4:2:0 HDR 10-bit"), qsTr("4:2:0 SDR 8-bit")]
                    ConsoleText {
                        required property string modelData
                        Layout.fillWidth: true
                        Layout.minimumWidth: 36
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        text: modelData
                    }
                }
                Repeater {
                    model: 20
                    Loader {
                        required property int index
                        readonly property int cellIndex: index - 1 - Math.floor(index / 5)
                        Layout.fillWidth: index % 5 !== 0
                        Layout.preferredWidth: index % 5 === 0 ? 64 : 176
                        Layout.minimumWidth: index % 5 === 0 ? 36 : 64
                        sourceComponent: index % 5 === 0 ? sizeLabel : resultCell
                        Component {
                            id: sizeLabel
                            ConsoleText {
                                text: ["4K", "1440p", "1080p", "720p"][Math.floor(index / 5)]
                                role: "caption"
                            }
                        }
                        Component {
                            id: resultCell
                            ConsoleButton {
                                objectName: "calibrationCell" + cellIndex
                                property var cell: wizard.bridge?.cells?.[cellIndex]
                                implicitHeight: 68
                                padding: 3
                                font.pixelSize: 13
                                enabled: Boolean(wizard.bridge?.resultsReady && cell?.state === "measured")
                                text: matrix.label(cell)
                                contentItem: Text {
                                    text: parent.text
                                    font: parent.font
                                    color: parent.enabled ? TsukiTheme.text : TsukiTheme.muted
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    wrapMode: Text.Wrap
                                }
                                Accessible.name: qsTr("%1, %2: %3").arg(["4K", "1440p", "1080p", "720p"][Math.floor(cellIndex / 4)])
                                    .arg([qsTr("4:4:4 HDR 10-bit"), qsTr("4:4:4 SDR 8-bit"), qsTr("4:2:0 HDR 10-bit"), qsTr("4:2:0 SDR 8-bit")][cellIndex % 4]).arg(text)
                                ToolTip.visible: hovered && cell?.state === "measured"
                                ToolTip.text: qsTr("Save this format. Decoder p99: %1 ms, image target: %2 Mbps.").arg(cell?.ms || 0).arg((cell?.image || 0) / 1000)
                                onClicked: wizard.bridge.apply(cellIndex)
                                onActiveFocusChanged: if (activeFocus) {
                                    const f = scroll.contentItem;
                                    const y = mapToItem(f.contentItem, 0, 0).y;
                                    if (y < f.contentY)
                                        f.contentY = y;
                                    else if (y + height > f.contentY + f.height)
                                        f.contentY = y + height - f.height;
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
