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
    QCOMPARE(prompt.minimumSize(), prompt.size());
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

  void scaledDisplay() {
    const auto question = QStringLiteral(
        "Request from core.session-hooks.controls (image 0123456789abcdef)\n"
        "Allow this plugin to read and change graph visibility, read requested bitrate, "
        "V-Sync and VRR mode, use player one's Start+Y to open its menu, receive D-pad, A and B "
        "actions only while its menu has focus and read plugin settings (video-filter/1 / brightness, "
        "video-pacing/1 / pacing, video-draw/1 / debanding, video-draw/1 / dithering) during playback?\n"
        "Remember this approval for this plugin and game.");
    for (QSize available : {QSize(1280, 720), QSize(683, 384), QSize(640, 360), QSize(480, 320),
                            QSize(400, 400)}) {
      const auto fit = Isolated::ApprovalLayout::fit(question, available);
      QVERIFY(fit.size.isValid());
      QVERIFY(fit.pixels >= 14 && fit.pixels <= 18);
      if (available.width() == 1280) QCOMPARE(fit.pixels, 18);
      QVERIFY(fit.size.width() + 32 <= available.width());
      QVERIFY(fit.size.height() + 44 <= available.height());
      QFont font;
      font.setPixelSize(fit.pixels);
      const QRect area = fit.textArea(fit.size);
      QVERIFY(area.width() >= 336);
      QVERIFY(area.bottom() < fit.size.height() - fit.margin - 44);
      QVERIFY(area.contains(QFontMetrics(font).boundingRect(area, fit.flags, question)));
    }
    // At 200% scaling the available width can require compact margins
    // even for a short question that still fits at full font size.
    const auto compact = Isolated::ApprovalLayout::fit("Disconnect the viewer?", {400, 400});
    QVERIFY(compact.size.isValid());
    QCOMPARE(compact.pixels, 18);
    QVERIFY(compact.textArea(compact.size).width() >= 336);
    QVERIFY(!Isolated::ApprovalLayout::fit("Allow?", {391, 400}).size.isValid());
    QVERIFY(!Isolated::ApprovalLayout::fit(question, {320, 240}).size.isValid());
    QVERIFY(!Isolated::ApprovalLayout::fit(QString(4096, 'x'), {640, 360}).size.isValid());
  }

  void dismissedOrClippedCannotApprove() {
    Isolated::Confirmation prompt(nullptr);
    int decisions = 0;
    prompt.askViewer("Disconnect the viewer?", [&](bool) { ++decisions; });
    QVERIFY(prompt.busy());
    prompt.dismiss();
    QVERIFY(!prompt.busy());
    QCOMPARE(decisions, 0);
    // Force overflow even on a tall display with narrow glyphs.
    prompt.askViewer(QStringLiteral("Request\n").repeated(512), [&](bool accepted) {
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
