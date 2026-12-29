// Scoped Qt reviewer for the SDK's virtual-only controller hook fixture.
// Use QT_QPA_PLATFORM=offscreen and set STREAMING_VIEWER_TEST_RUNTIME to
// the matching runtime Rust libtest executable. No host or profile is opened.
#include "../confirmation.h"
#include "viewer.h"
#include <QtTest>

using namespace StreamingQt;

class ControllerWorkerTest : public QObject {
  Q_OBJECT
private slots:
  void review() {
    const auto runtime = qEnvironmentVariable("STREAMING_VIEWER_TEST_RUNTIME");
    QVERIFY2(QFileInfo(runtime).isFile(), "Provide the SDK runtime libtest executable");
    const QString fixture = "input::sdl::snapshot::tests::cooperation::isolated_snapshot_optional_controller_hooks";
    const QList<bool> decisions{false, true, false, true, true};
    const QList<QByteArray> expected{
        "test-effects trim denied lx=1638 motors=1000/2000 trigger=500/0 other=1000/2000",
        "test-effects trim approved lx=0 motors=400/800 trigger=200/0 other=1000/2000",
        "test-effects trim revoked lx=1638 motors=1000/2000 trigger=500/0 other=1000/2000"
    };
    int reviews = 0, effects = 0;
    QString digest;
    Isolated::Confirmation dialog(nullptr);
    ViewerHost host;
    host.ask = [&](const QString &text, ViewerHost::Decision reply) {
      QVERIFY(reviews < decisions.size());
      QCOMPARE(digest.size(), 64);
      QVERIFY2(text.startsWith("Request from core.session-hooks.trim (image " + digest.left(16) + ")\n"),
               qPrintable(text));
      const bool adjustment = reviews == 2 || reviews == 4;
      if (adjustment) {
        QVERIFY(text.contains("10%") && text.contains("40%") && text.contains("rumble"));
        QVERIFY(!text.contains("read player"));
      } else {
        QVERIFY(text.contains("stick movement") && text.contains("5%"));
        QVERIFY(!text.contains("rumble"));
      }
      QVERIFY(text.contains("player one") && text.contains("focus"));
      const bool accepted = decisions.at(reviews++);
      qInfo().noquote() << (accepted ? "allow" : "deny") << text;
      dialog.askViewer(text, std::move(reply));
      QVERIFY(dialog.busy() && dialog.isVisible());
      if (accepted) QTest::keyClick(&dialog, Qt::Key_Right);
      QTest::keyClick(&dialog, Qt::Key_Return);
      QVERIFY(!dialog.busy() && !dialog.isVisible());
    };
    host.dismiss = [&] { dialog.dismiss(); };
    ViewerSession session;
    ViewerFollowup next;
    session.start({});
    QProcess child;
    auto environment = QProcessEnvironment::systemEnvironment();
    environment.insert("STREAMING_CONTROLLER_REVIEW", "required");
    child.setProcessEnvironment(environment);
    auto lines = [&] {
      while (child.canReadLine()) {
        const auto line = child.readLine().trimmed();
        if (line.startsWith("ui-viewer-")) {
          session.receive(line, host, child, next);
        } else if (line.startsWith("test-image trim ")) {
          QVERIFY(digest.isEmpty());
          digest = QString::fromLatin1(line.split(' ').last());
          QVERIFY(QRegularExpression("^[0-9a-f]{64}$").match(digest).hasMatch());
          qInfo().noquote() << line;
        } else if (line.startsWith("test-effects trim ")) {
          QVERIFY(effects < expected.size());
          QCOMPARE(line, expected.at(effects));
          ++effects;
          qInfo().noquote() << line;
          if (effects == 2) session.stop(host, child);
        }
      }
    };
    connect(&child, &QProcess::readyReadStandardOutput, &child, lines);
    connect(&child, &QProcess::started, &child, [&] { session.connected(child); });
    child.start(runtime, {"--ignored", "--exact", fixture, "--test-threads=1", "--nocapture"});
    QVERIFY(child.waitForStarted(10000));
    QTRY_VERIFY_WITH_TIMEOUT(child.state() == QProcess::NotRunning, 60000);
    lines();
    if (child.exitCode() != 0) qWarning().noquote() << child.readAllStandardError().right(4096);
    QCOMPARE(child.exitStatus(), QProcess::NormalExit);
    QCOMPARE(child.exitCode(), 0);
    QCOMPARE(reviews, decisions.size());
    QCOMPARE(effects, expected.size());
    QVERIFY(!next.live());
  }
};

QTEST_MAIN(ControllerWorkerTest)
#include "test_controller_worker.moc"
