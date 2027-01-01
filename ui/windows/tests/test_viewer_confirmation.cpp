#include "../confirmation.h"
#include "../streamcontrols.h"
#include "../launchercontrollers.h"
#include <QtTest>

// The launcher is hidden while playback owns its own window. Test the real
// parentless host dialog with local synthetic key events and no live session.
class ViewerConfirmationTest : public QObject {
  Q_OBJECT

private slots:
  void launcherControllers() {
#ifdef LAUNCHER_SDL_GAMEPAD
    using namespace StreamingQt::LauncherInput;
    struct Output { int on = 0, off = 0; } output;
    PadDevices source;
    SDL_VirtualJoystickDesc desc;
    SDL_INIT_INTERFACE(&desc);
    desc.type = SDL_JOYSTICK_TYPE_GAMEPAD;
    desc.nbuttons = 4;
    desc.button_mask = (1u << SDL_GAMEPAD_BUTTON_SOUTH) | (1u << SDL_GAMEPAD_BUTTON_WEST) |
                       (1u << SDL_GAMEPAD_BUTTON_BACK) | (1u << SDL_GAMEPAD_BUTTON_START);
    desc.name = "Test gamepad";
    desc.userdata = &output;
    desc.Rumble = [](void *data, Uint16 low, Uint16 high) {
      auto *motors = static_cast<Output *>(data);
      if (low || high) ++motors->on;
      else ++motors->off;
      return true;
    };
    const auto id = SDL_AttachVirtualJoystick(&desc);
    QVERIFY(id);
    bool hidden = false;
    auto visible = [&] {
      QVector<Sample> samples;
      for (const auto &sample : source.samples())
        if (sample.id == id && !hidden) samples.append(sample);
      return samples;
    };
    QWindow launcher;
    launcher.resize(320, 180);
    Isolated::LauncherControllers info(&launcher, source, visible);
    launcher.show();
    launcher.requestActivate();
    QTRY_VERIFY(launcher.isActive());
    auto shortcut = [&] {
      QTest::keyClick(&launcher, Qt::Key_I, Qt::ControlModifier | Qt::AltModifier | Qt::ShiftModifier);
    };
    const auto takeFocus = [&] {
      launcher.requestActivate();
      QTRY_COMPARE(QGuiApplication::focusWindow(), &launcher);
    };
    const auto panel = [&]() -> QWindow * {
      auto *focus = QGuiApplication::focusWindow();
      return info.owns(focus) && focus->isVisible() ? focus : nullptr;
    };
    auto tick = [&] { return info.update(QGuiApplication::focusWindow(), visible(), true); };
    QVERIFY(!tick());
    launcher.setProperty("sessionOwnsInput", true);
    shortcut();
    QVERIFY(!panel());
    launcher.setProperty("sessionOwnsInput", false);
    shortcut();
    QTRY_VERIFY(panel() && panel()->isVisible());
    QVERIFY(!tick());
    QCOMPARE(panel()->transientParent(), &launcher);
    QCOMPARE(output.on, 0);
    QTest::keyClick(panel(), Qt::Key_Return);
    QCOMPARE(output.on, 1);
    QVERIFY(panel());
    auto *dialog = panel();
    QTest::keyClick(dialog, Qt::Key_Escape);
    QTRY_VERIFY(!dialog->isVisible());
    QVERIFY(output.off > 0);
    takeFocus();

    auto *joystick = SDL_GetGamepadJoystick(SDL_GetGamepadFromID(id));
    QVERIFY(joystick);
    for (int button : {1, 2, 3}) QVERIFY(SDL_SetJoystickVirtualButton(joystick, button, true));
    QVERIFY(tick());
    QTRY_VERIFY(panel());
    hidden = true;
    QVERIFY(tick());
    QTRY_VERIFY(!dialog->isVisible());
    takeFocus();
    QVERIFY(!tick()); // Remaining held input cannot reopen a closed list.
    hidden = false;
    QVERIFY(!tick());
    shortcut();
    QTRY_VERIFY(panel());
    launcher.setProperty("sessionOwnsInput", true);
    QVERIFY(tick());
    QTRY_VERIFY(!dialog->isVisible());
    launcher.setProperty("sessionOwnsInput", false);
    takeFocus();
    shortcut();
    QTRY_VERIFY(panel());
    QVERIFY(SDL_DetachVirtualJoystick(id));
    QTest::keyClick(panel(), Qt::Key_Return);
    QCOMPARE(output.on, 1);
    QVERIFY(tick());
    QTRY_VERIFY(!dialog->isVisible());
    source.releaseForPlayback();
#else
    QSKIP("Requires SDL3");
#endif
  }

  void liveSelection() {
    using Item = StreamingQt::ViewerControl;
    Isolated::StreamControls panel;
    QList<Item> rows;
    for (int i = 0; i < 16; ++i) {
      Item row;
      row.label = QStringLiteral("Sharpness %1").arg(i + 1);
      row.owner = QStringLiteral("core.video-draw.test");
      row.selected = 20;
      row.last = 100;
      rows.append(row);
    }
    int decisions = 0, row = -1, value = -1;
    panel.choose(rows, [&](int index, int offset) { ++decisions; row = index; value = offset; });
    QTRY_VERIFY(panel.isVisible() && panel.isActive());
    bool busy = false;
    panel.choose(rows, [&](int index, int) { busy = index < 0; });
    QVERIFY(busy);
    panel.resize(400, 300);
    auto press = [&](const QString &button) {
      const int key = panel.routePadButton(0, button).toInt();
      QVERIFY(key > 0);
      QTest::keyClick(&panel, Qt::Key(key));
    };
    press("south"); // The unchanged value cannot be submitted.
    QCOMPARE(decisions, 0);
    for (int i = 0; i < rows.size() + 1; ++i) press("down");
    press("r");
    press("right");
    press("south");
    QCOMPARE(row, 15);
    QCOMPARE(value, 31);
    QCOMPARE(decisions, 1);
    QVERIFY(!panel.isVisible());
    panel.dismiss();
    QCOMPARE(decisions, 1);
  }

  void controllerReview() {
    using Item = StreamingQt::ViewerControl;
    QJsonArray devices;
    for (int slot = 1; slot <= 16; ++slot) {
      devices.append(QJsonObject{{"slot", slot}, {"name", "Wireless controller"},
                                {"power", QJsonArray{2, 75}}, {"identify", true},
                                {"saved", false}, {"shared", slot == 16}});
    }
    const auto rows = Item::read({{"devices", devices},
                                  {"source", QJsonArray{"core.controller-source.test", "1234567890abcdef"}}}, {});
    QCOMPARE(rows.size(), 16);
    QVERIFY(rows.last().owner.contains("75%"));
    Isolated::StreamControls panel;
    int decisions = 0;
    QByteArray action;
    auto reply = [&](int index, int offset) {
      ++decisions;
      if (index >= 0 && index < rows.size()) action = rows.at(index).command(offset);
    };
    panel.choose(rows, reply);
    QTRY_VERIFY(panel.isVisible() && panel.isActive());
    panel.resize(320, 200);
    QTRY_VERIFY(panel.width() < 520);
    // Navigate beyond the single visible row. Do not cycle a device's
    // action merely by selecting its name.
    for (int i = 0; i < 15; ++i) QTest::keyClick(&panel, Qt::Key_Down);
    QTest::mouseClick(&panel, Qt::LeftButton, {}, {panel.width() - 27, 80});
    QTest::keyClick(&panel, Qt::Key_Return);
    QCOMPARE(decisions, 0);
    QTest::mouseClick(&panel, Qt::LeftButton, {}, {panel.width() - 27, 109});
    QTest::keyClick(&panel, Qt::Key_Right);
    QTest::keyClick(&panel, Qt::Key_Return);
    QCOMPARE(decisions, 1);
    QCOMPARE(action, QByteArray("device 16 stop"));
    panel.choose(rows, reply);
    QTRY_VERIFY(panel.isVisible() && panel.isActive());
    QTest::keyClick(&panel, Qt::Key_Return);
    QCOMPARE(decisions, 1);
    QTest::keyClick(&panel, Qt::Key_Right);
    QTest::keyClick(&panel, Qt::Key_Return);
    QCOMPARE(decisions, 2);
    QCOMPARE(action, QByteArray("device 1 identify"));
  }

  void cancelOrRevokeControls() {
    Isolated::StreamControls panel;
    StreamingQt::ViewerControl guide;
    guide.kind = StreamingQt::ViewerControl::Guide;
    guide.label = QStringLiteral("Press Guide");
    int decisions = 0;
    auto reject = [&](int index, int) { ++decisions; QCOMPARE(index, -1); };
    panel.choose({}, reject);
    QCOMPARE(decisions, 1);
    panel.choose({guide}, reject);
    QTRY_VERIFY(panel.isVisible() && panel.isActive());
    QTest::keyClick(&panel, Qt::Key_Escape);
    QCOMPARE(decisions, 2);
    panel.choose({guide}, reject);
    QTRY_VERIFY(panel.isVisible() && panel.isActive());
    panel.dismiss();
    QTest::keyClick(&panel, Qt::Key_Return);
    QCOMPARE(decisions, 2);
    QVERIFY(!panel.isVisible());
    panel.choose({guide}, reject);
    QTRY_VERIFY(panel.isVisible() && panel.isActive());
    QTest::mouseClick(&panel, Qt::LeftButton, {}, {panel.width() / 4, panel.height() - 35});
    QCOMPARE(decisions, 3);
    QVERIFY(!panel.isVisible());
  }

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
        "Request from core.session-hooks.xanderfrangos.moonlight-menu (image 0123456789abcdef)\n"
        "Allow this plugin to read graph visibility, change graph visibility, read plugin settings "
        "(video-draw/1 / debanding, video-draw/1 / dithering, video-draw/1 / sharp, video-pacing/1 / pacing), "
        "read requested bitrate, V-Sync and VRR mode, open its menu on any controller's Start+Y and receive "
        "D-pad, stick, A and B actions while focused during this playback? "
        "Menu focus pauses game input from all controllers. Start+Y goes back.\n"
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

  void disclosureUnavailable_data() {
    QTest::addColumn<int>("state");
    QTest::newRow("narrow-window") << 0;
    QTest::newRow("clipped-text") << 1;
    QTest::newRow("hidden-window") << 2;
    QTest::newRow("minimized-window") << 3;
  }

  void disclosureUnavailable() {
    QFETCH(int, state);
    Isolated::Confirmation prompt(nullptr);
    int decisions = 0;
    bool accepted = true;
    prompt.askViewer("Allow this plugin to change the graph?",
                     [&](bool result) { ++decisions; accepted = result; });
    QVERIFY(prompt.busy());
    QTest::keyClick(&prompt, Qt::Key_Right);
    if (state == 3) {
      prompt.showMinimized();
    } else if (state == 2) {
      prompt.hide();
    } else {
      // A window manager can override the requested minimum on a new screen.
      prompt.setMinimumSize({0, 0});
      if (state == 1) prompt.resize(prompt.width(), 70);
      else prompt.resize(260, prompt.height());
    }
    QTest::keyClick(&prompt, Qt::Key_Return);
    QCOMPARE(decisions, 1);
    QVERIFY(!accepted);
    QVERIFY(!prompt.busy());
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
