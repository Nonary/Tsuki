import QtQuick
import QtTest
import ".."

TestCase {
    name: "BitrateIntent"
    BitrateIntent {
        id: rate
    }
    function test_codec_switch_and_restore() {
        compare(rate.value, 10000);
        rate.codec = "hevc-444";
        compare(rate.value, 20000);
        rate.codec = "pyrowave10-444";
        rate.hdr = true;
        compare(rate.value, 200000);
        rate.restore(450000);
        rate.unlocked = true;
        rate.codec = "hevc10";
        rate.changedFamily();
        compare(rate.value, 450000);
        rate.unlocked = false;
        rate.changedFamily();
        compare(rate.value, 150000);
        rate.restore(0);
        compare(rate.value, 10000);
        rate.restore("invalid");
        compare(rate.manualKbps, 0);
    }
}
