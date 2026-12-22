import QtQuick
import QtQuick.Controls
import QtTest
import ".."

Item {
    width:800;height:600
    ModeSettings {id:mode;refreshRates:[120];screens:[{width:1920,height:1080,refreshRate:120,devicePixelRatio:1}]}
    SignalSpy {id:edits;target:mode;signalName:"committed"}
    TestCase {
        name:"StreamModes";when:windowShown
        function init() {
            edits.clear();mode.refreshRates=[120];mode.belowRefresh=false;mode.restore(1280,720,60);
        }
        function test_maximum_and_custom() {
            mode.refreshRates=[60,120];mode.restore(1920,1080,120);
            mode.belowRefresh=true;compare(mode.fps,116);
            compare(mode.frameRates().map(r=>r.n),[30,59,60,116,0]);
            mode.belowRefresh=false;compare(mode.fps,120);
            mode.selectRate(116,false);mode.belowRefresh=true;mode.belowRefresh=false;compare(mode.fps,116);
            mode.belowRefresh=true;
            const dlg=findChild(mode,"modeEditor"); dlg.edit(false);tryCompare(dlg,"opened",true);
            findChild(dlg,"modeFirst").text="120";findChild(dlg,"modeDone").clicked();
            compare(mode.fps,120);compare(mode.fpsPreset,"custom");
            mode.restore(1920,1080,120,"custom");mode.belowRefresh=false;
            compare(mode.rateRow.displayText,"Custom 120 FPS");
            mode.rateRow.activated(mode.rateRow.model.findIndex(r=>r.n===120 && !r.custom));
            mode.belowRefresh=true;compare(mode.fps,116);compare(mode.fpsPreset,"maximum");
            mode.refreshRates=[144];compare(mode.fps,138);mode.belowRefresh=false;compare(mode.fps,144);
            mode.refreshRates=[];compare(mode.fps,120);
        }
        function test_screens_and_draft(){
            compare(mode.frameRates().map(r=>r.n),[30,60,116,120,0]);verify(mode.resolutions().find(r=>r.w===1920).label.includes("Native"))
            mode.restore(1000,700,77);compare(mode.streamWidth,1000);verify(mode.frameRates().find(r=>r.n===77).label.startsWith("Custom"))
            let dlg=findChild(mode,"modeEditor");dlg.edit(false);tryCompare(dlg,"opened",true)
            let field=findChild(dlg,"modeFirst"),done=findChild(dlg,"modeDone");field.text="9";compare(done.enabled,false);field.text="90";dlg.reject();compare(mode.fps,77);compare(edits.count,0)
            dlg.edit(false);tryCompare(dlg,"opened",true);field.text="90";done.clicked();compare(mode.fps,90);compare(edits.count,1)
            mode.screens=[];compare(mode.fps,90);mode.restore(8192,8192,1);compare(mode.streamWidth,1280);compare(mode.fps,60)
        }
    }
}
