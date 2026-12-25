#include "../clientbridge.h"
#include <QFile>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QtTest>

using StreamingQt::CalibrationBridge;

// Fake process output exercises only the trust/lifetime/persistence boundary.
// Rust tests separately exercise the real transport and counters.
class CalibrationTest : public QObject {
  Q_OBJECT
private slots:
  void changesAndLateRepliesNeverApply() {
    QTemporaryDir dir;
    QVERIFY(dir.isValid());
    QCoreApplication::setOrganizationName("Moonlight7Test");
    QCoreApplication::setApplicationName("calibration");
    QSettings::setDefaultFormat(QSettings::IniFormat);
    QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, dir.path());
    QFile script(dir.filePath("backend"));
    QVERIFY(script.open(QIODevice::WriteOnly));
    script.write(R"(#!/bin/sh
[ "$1" = ui-calibration-v1 ] || exit 1
proof=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
hold="$0.hold"
case "$2" in
bandwidth)
  [ "$5" = 60 ] || exit 1
  echo 'probe 100000 125'
  if [ -e "$hold" ]; then read -r unused; fi
  echo "budget $proof 100000 100000 120000 125 21910 21910";;
decoder)
  [ "$7" = "$proof" ] && [ "$8" = 100000 ] || exit 1
  echo 'testing 3'
  if [ -e "$hold" ]; then read -r unused; fi
  echo 'cell 3 measured 95000 80000 3 1 19.000'
  for i in 0 1 2 4 5 6 7 8 9 10 11 12 13 14 15; do echo "cell $i unavailable hdr"; done;;
verify)
  [ "$6" = "$proof" ] && [ "$7" = pyrowave ] || exit 1
  if [ -e "$hold" ]; then read -r unused; fi
  echo "verified $proof";;
esac
)");
    script.close();
    QVERIFY(script.setPermissions(QFileDevice::ReadOwner | QFileDevice::ExeOwner));
    QFile hold(script.fileName() + ".hold");
    auto block = [&] { QVERIFY(hold.open(QIODevice::WriteOnly)); hold.close(); };
    const QString ep = "192.0.2.10", other = "192.0.2.11";
    const QVariantMap old{{"codec", "hevc"}, {"kbps", 0}, {"muted", true}};
    Client client(script.fileName());
    client.saveVideo(ep, old);
    client.saveVideo(other, old);
    auto *bridge = client.calibration();
    QSignalSpy applied(bridge, &CalibrationBridge::profileApplied);
    bridge->configure(ep, "61", 60, 1);

    block();
    QVERIFY(bridge->testBandwidth());
    QTRY_VERIFY(bridge->message().contains("125"));
    QVERIFY(!client.run("probe", ep, {}));
    bridge->configure(other, "62", 60, 1);
    QVERIFY(bridge->stopping());
    QTRY_VERIFY(!bridge->busy());
    QVERIFY(!bridge->bandwidthReady());
    QVERIFY(!bridge->apply(3));
    QVERIFY(hold.remove());

    QVERIFY(bridge->testBandwidth());
    QTRY_VERIFY(bridge->bandwidthReady());
    bridge->configure(other, "62", 60, 2);
    QVERIFY(!bridge->bandwidthReady());
    bridge->configure(ep, "61", 60, 1);
    QVERIFY(bridge->testBandwidth());
    QTRY_VERIFY(bridge->bandwidthReady());
    block();
    QVERIFY(bridge->testDecoder());
    QTRY_COMPARE(bridge->cells()[3].toMap().value("state").toString(), "testing");
    bridge->stop();
    QTRY_VERIFY(!bridge->busy());
    QVERIFY(bridge->bandwidthReady());
    QVERIFY(!bridge->resultsReady());
    QVERIFY(!bridge->apply(3));
    QVERIFY(hold.remove());

    QVERIFY(bridge->testDecoder());
    QTRY_VERIFY(bridge->resultsReady());
    QVERIFY(!bridge->apply(0));
    block();
    QVERIFY(bridge->apply(3));
    // While Verify is in flight, a different UUID at the same address
    // invalidates the entire measurement, not just the visible cell.
    bridge->availability(ep, "paired", "63");
    QTRY_VERIFY(!bridge->busy());
    QVERIFY(!bridge->resultsReady());
    QVERIFY(!bridge->canProbe());
    QCOMPARE(applied.count(), 0);
    QCOMPARE(client.videoProfile(ep), old);
    QVERIFY(hold.remove());

    bridge->availability(ep, "paired", "61");
    QVERIFY(bridge->testBandwidth());
    QTRY_VERIFY(bridge->bandwidthReady());
    QVERIFY(bridge->testDecoder());
    QTRY_VERIFY(bridge->resultsReady());
    QVERIFY(bridge->apply(3));
    QVERIFY(!bridge->apply(3));
    QTRY_COMPARE(applied.count(), 1);
    QVERIFY(!bridge->apply(3));
    QCOMPARE(client.videoProfile(other), old);
    const QVariantMap committed{{"width", 3840}, {"height", 2160}, {"fps", 60},
                                {"codec", "pyrowave"}, {"hdr", false},
                                {"kbps", 95000}, {"pace", 125}, {"muted", true}};
    QCOMPARE(Client(script.fileName()).videoProfile(ep), committed);
  }
};

QTEST_GUILESS_MAIN(CalibrationTest)
#include "test_calibration_bridge.moc"
