#pragma once

#include <QKeyEvent>
#include <QMouseEvent>
#include <QPainter>
#include <QRasterWindow>
#include <QTimer>
#include <QScreen>
#include <functional>
#include <utility>

namespace Isolated {

// A host-drawn prompt. Nothing in this window, including pairing PINs, is
// captured by the scene, and the scene cannot post key events to it.
class Confirmation final : public QRasterWindow {
  Q_OBJECT
  QString question;
  QImage code;
  QTimer expiry, approval;
  bool allow = false, pin = false;
  int textFlags = Qt::AlignCenter | Qt::TextWordWrap;
  std::function<void(bool)> answer;
  QRect button(bool affirmative) const {
    return {width() / 2 + (affirmative ? 12 : -168), height() - 68, 156, 44};
  }
  void finish(bool accepted) {
    approval.stop();
    auto done = std::exchange(answer, {});
    hide();
    if (done) done(accepted);
  }
  void paintEvent(QPaintEvent *) override {
    QPainter p(this);
    p.fillRect(QRect(QPoint(), size()), QColor("#192331"));
    p.setPen(Qt::white);
    QFont f;
    f.setPixelSize(18);
    p.setFont(f);
    const int offset = code.isNull() ? 0 : code.height() + 12;
    if (offset) p.drawImage((width() - code.width()) / 2, 24, code);
    p.drawText(QRect(28, 24 + offset, width() - 56, height() - 110 - offset), textFlags, question);
    for (bool yes : {false, true}) {
      if (yes && pin) continue;
      p.fillRect(button(yes), QColor(yes == allow ? "#236fb6" : "#323e50"));
      p.drawText(button(yes), Qt::AlignCenter, yes ? tr("Allow") : tr("Cancel"));
    }
  }
  void keyPressEvent(QKeyEvent *e) override {
    if (e->isAutoRepeat()) return;
    switch (e->key()) {
    case Qt::Key_Escape:
      finish(false);
      break;
    case Qt::Key_Tab:
    case Qt::Key_Left:
    case Qt::Key_Right:
      allow = !pin && !allow;
      update();
      break;
    case Qt::Key_Return:
    case Qt::Key_Enter:
      finish(allow);
      break;
    }
  }
  void mousePressEvent(QMouseEvent *e) override {
    if (e->button() != Qt::LeftButton) return;
    if (button(false).contains(e->position().toPoint()))
      finish(false);
    else if (!pin && button(true).contains(e->position().toPoint()))
      finish(true);
  }
  void closeEvent(QCloseEvent *) override { finish(false); }

public:
  explicit Confirmation(QWindow *parent) {
    setObjectName("isolatedLauncherConfirmation");
    setTransientParent(parent);
    setModality(Qt::ApplicationModal);
    setFlags(Qt::Dialog | Qt::WindowTitleHint | Qt::WindowCloseButtonHint);
    setTitle(tr("Tsuki — Launcher request"));
    setMinimumSize({530, 248});
    resize(580, 260);
    approval.setSingleShot(true);
    connect(&approval, &QTimer::timeout, this, [this] { finish(false); });
    expiry.setSingleShot(true);
    connect(&expiry, &QTimer::timeout, this, [this] {
      code = {};
      update();
    });
  }
  // Both pairing methods stay in the host prompt, outside the scene's pixels.
  void showCode(const QString &modules, int side) {
    if (!busy() || !pin || side < 21 || side > 65 || modules.size() != side * side) return;
    const int cell = 280 / (side + 8);
    code = QImage((side + 8) * cell, (side + 8) * cell, QImage::Format_RGB32);
    code.fill(Qt::white);
    QPainter p(&code);
    for (int i = 0; i < modules.size(); ++i)
      if (modules[i] == '1')
        p.fillRect((4 + i % side) * cell, (4 + i / side) * cell, cell, cell, Qt::black);
    resize(580, 520);
    expiry.start(120000);
    update();
  }
  Q_INVOKABLE QVariant routePadButton(QVariant, QVariant button) {
    const auto key = button.toString();
    if (key == "south") return int(Qt::Key_Return);
    if (key == "east") return int(Qt::Key_Escape);
    if (key == "left" || key == "right") return int(Qt::Key_Tab);
    return 0;
  }
  bool launcherActive() const { return transientParent() && transientParent()->isActive(); }
  bool busy() const { return bool(answer); }
  void dismiss() {
    approval.stop();
    answer = {};
    hide();
  }
  void ask(QString text, std::function<void(bool)> reply, bool showPin = false) {
    if (busy() || !transientParent() || (!showPin && !transientParent()->isActive())) {
      reply(false);
      return;
    }
    display(std::move(text), std::move(reply), showPin);
  }

  // The active playback window belongs to the companion process. Use a
  // separate trusted dialog, independent of the hidden launcher's scene.
  void askViewer(QString text, std::function<void(bool)> reply) {
    if (busy() || transientParent()) {
      reply(false);
      return;
    }
    setObjectName("viewerConfirmation");
    setTitle(tr("Tsuki — Stream request"));
    display(std::move(text), std::move(reply), false);
  }

private:
  void display(QString text, std::function<void(bool)> reply, bool showPin) {
    answer = std::move(reply);
    question = std::move(text);
    code = {};
    expiry.stop();
    textFlags = Qt::AlignCenter | Qt::TextWordWrap;
    if (!showPin) {
      // Never ask for approval if the complete question would be clipped.
      QFont font;
      font.setPixelSize(18);
      const auto available = screen()->availableGeometry();
      const int w = qMin(720, available.width() - 32);
      const auto area = QRect(0, 0, w - 64, 1024);
      auto textBounds = QFontMetrics(font).boundingRect(area, textFlags, question);
      if (textBounds.width() > w - 56) {
        // Provider-issued tokens can be longer than one line. Show every
        // character, or decline if the whole question still cannot fit.
        textFlags = Qt::AlignCenter | Qt::TextWrapAnywhere;
        textBounds = QFontMetrics(font).boundingRect(area, textFlags, question);
      }
      const int h = qMax(260, textBounds.height() + 122);
      if (w < 530 || h > available.height() - 44 || textBounds.width() > w - 56)
        return finish(false);
      resize(w, h);
      approval.start(45000);
    } else resize(580, 260);
    pin = showPin;
    allow = false;
    show();
    update();
    requestActivate();
  }
};

} // namespace Isolated
