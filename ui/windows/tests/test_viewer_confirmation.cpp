#include "../confirmation.h"
#include <QtTest>

// The launcher is hidden while playback owns its own window. Test the real
// parentless host dialog with local synthetic key events and no live session.
class ViewerConfirmationTest : public QObject {
  Q_OBJECT

private slots:
  void decision_data() {
    QTest::addColumn<bool>("approve");
    QTest::newRow("defaults-to-cancel") << false;
    QTest::newRow("explicit-approval") << true;
  }

  void decision() {
    QFETCH(bool, approve);
    Isolated::Confirmation prompt(nullptr);
    int decisions = 0;
    bool accepted = false;
    prompt.askViewer(
      QStringLiteral("Request from core.session-hooks.controls (image 0123456789abcdef)\n"
        "Allow this plugin to read graph visibility, change graph visibility, read requested bitrate, "
        "V-Sync and VRR mode, use player one's Start+Y to open its menu and receive D-pad, A and B "
        "actions only while its menu has focus, read plugin settings (video-filter/1 / brightness, "
        "video-pacing/1 / enabled, video-draw/1 / deband, video-draw/1 / sharpness, "
        "video-draw/1 / strength, video-draw/1 / mode, video-draw/1 / dither) during this playback?"),
      [&](bool result) { ++decisions; accepted = result; });
    QVERIFY(prompt.busy());
    QVERIFY(prompt.isVisible());
    QCOMPARE(prompt.objectName(), QStringLiteral("viewerConfirmation"));
    QVERIFY(prompt.width() <= prompt.screen()->availableGeometry().width());
    QVERIFY(prompt.height() <= prompt.screen()->availableGeometry().height());
    bool declined = false;
    prompt.askViewer("Second request", [&](bool result) { declined = !result; });
    QVERIFY(declined);
    QVERIFY(prompt.busy());
    if (approve) QTest::keyClick(&prompt, Qt::Key_Right);
    QTest::keyClick(&prompt, Qt::Key_Return);
    QCOMPARE(decisions, 1);
    QCOMPARE(accepted, approve);
    QVERIFY(!prompt.busy());
    QVERIFY(!prompt.isVisible());
  }

  void dismissedOrClippedCannotApprove() {
    Isolated::Confirmation prompt(nullptr);
    int decisions = 0;
    prompt.askViewer("Disconnect the viewer?", [&](bool) { ++decisions; });
    QVERIFY(prompt.busy());
    prompt.dismiss();
    QVERIFY(!prompt.busy());
    QCOMPARE(decisions, 0);
    prompt.askViewer(QString(4096, 'x'), [&](bool accepted) {
      QVERIFY(!accepted);
      ++decisions;
    });
    QVERIFY(!prompt.busy());
    QVERIFY(!prompt.isVisible());
    QCOMPARE(decisions, 1);
  }
};

QTEST_MAIN(ViewerConfirmationTest)
#include "test_viewer_confirmation.moc"
