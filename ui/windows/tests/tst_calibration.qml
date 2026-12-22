import QtQuick
import QtQuick.Controls
import QtTest
import ".."

Item {
    ApplicationWindow {
    id: win
    width: 800
    height: 520
    visible: true
    QtObject {
        id: worker
        property bool busy: false
        property bool stopping: false
        property bool bandwidthReady: false
        property bool resultsReady: false
        property bool canProbe: true
        property var budget: ({})
        property var cells: []
        property string message: ""
        property string endpoint: ""
        property string identity: ""
        property int applied: -1
        property int fps: 0
        signal profileApplied(string ep)
        function configure(ep, id, rate, target) {
            endpoint = ep;
            identity = id;
            fps = rate;
            bandwidthReady = false;
            resultsReady = false;
        }
        function closeWizard() { configure("", "", 0, 0); }
        function testBandwidth() { busy = true; }
        function testDecoder() { busy = true; return true; }
        function stop() { stopping = true; }
        function back() { resultsReady = false; }
        function apply(index) { applied = index; profileApplied(endpoint); }
    }
    CalibrationWizard {
        id: wizard
        bridge: worker
    }
    }
    TestCase {
        name: "CalibrationWizard"
        when: windowShown
        function test_result_gate_and_explicit_commit() {
            wizard.openFor([{endpoint: "pc1", identity: "61", label: "PC #1"},
                            {endpoint: "pc2", identity: "62", label: "PC #2"}], "pc2", 120);
            tryCompare(wizard, "opened", true);
            compare(worker.endpoint, "pc2");
            compare(worker.identity, "62");
            compare(worker.fps, 120);
            const next = findChild(wizard, "calibrationNext");
            const run = findChild(wizard, "calibrationRun");
            verify(next && run);
            verify(!next.enabled);
            run.clicked();
            verify(worker.busy);
            run.clicked();
            verify(worker.stopping);
            worker.busy = worker.stopping = false;
            worker.bandwidthReady = true;
            verify(next.enabled);
            next.clicked();
            tryCompare(wizard, "second", true);
            const matrix = findChild(wizard, "calibrationMatrix");
            const cell = matrix.children.find(loader => loader.item?.objectName === "calibrationCell3")?.item;
            verify(cell);
            worker.cells = [{state: "hdr"}, {}, {}, {state: "measured", wire: 95000, tier: 3, quality: 1}];
            verify(!cell.enabled);
            worker.busy = false;
            worker.resultsReady = true;
            tryCompare(cell, "enabled", true);
            verify(cell.text.includes("Can't keep up"));
            compare(worker.applied, -1);
            win.requestActivate();
            cell.forceActiveFocus();
            tryCompare(cell, "activeFocus", true);
            keyClick(Qt.Key_Return);
            compare(worker.applied, 3);
            tryCompare(wizard, "visible", false);
            compare(worker.endpoint, "");
        }
    }
}
