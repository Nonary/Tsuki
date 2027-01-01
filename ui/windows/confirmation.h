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

// Measure the complete disclosure in logical pixels. A scaled handheld
// display can have less than 400 pixels of available height.
struct ApprovalLayout {
  static constexpr int buttonWidth = 156;
  static constexpr int halfGap = 12;
  static constexpr int rowWidth = 2 * (buttonWidth + halfGap);
  QSize size;
  int pixels = 18;
  int flags = Qt::AlignCenter | Qt::TextWordWrap;
  int margin = 24;

  // Leave room for a 44-pixel button row and a gap above it.
  QMargins insets() const { return {margin + 4, margin, margin + 4, 44 + 2 * margin}; }
  QRect textArea(QSize window) const { return QRect(QPoint(), window).marginsRemoved(insets()); }

  static ApprovalLayout fit(const QString &question, QSize available) {
    const int w = qMin(720, available.width() - 32);
    for (int pixels = 18; pixels >= 14; --pixels) {
      ApprovalLayout layout;
      layout.pixels = pixels;
      // Keep both buttons inside the same margins as the disclosure.
      if (pixels == 14 || w < rowWidth + layout.insets().left() + layout.insets().right())
        layout.margin = 8;
      QFont font;
      font.setPixelSize(pixels);
      const QFontMetrics metrics(font);
      const auto margins = layout.insets();
      const int width = w - margins.left() - margins.right();
      if (width < rowWidth) return {};
      const QRect area(0, 0, width - 8, 1024);
      auto bounds = metrics.boundingRect(area, layout.flags, question);
      if (bounds.width() > width) {
        // Provider identifiers may be wider than one line.
        layout.flags = Qt::AlignCenter | Qt::TextWrapAnywhere;
        bounds = metrics.boundingRect(area, layout.flags, question);
      }
      const int h = qMax(260, bounds.height() + margins.top() + margins.bottom() + 6);
      layout.size = {w, h};
      if (h <= available.height() - 44 && bounds.width() <= width)
        return layout;
    }
    return {};
  }
};

// A host-drawn prompt. Nothing in this window, including pairing PINs, is
// captured by the scene, and the scene cannot post key events to it.
class Confirmation final : public QRasterWindow {
  Q_OBJECT
  QString question;
  QImage code;
  QTimer expiry, approval;
  bool allow = false, pin = false;
  ApprovalLayout layout;
  std::function<void(bool)> answer;
  QRect button(bool affirmative) const {
    const int offset = affirmative ? ApprovalLayout::halfGap : -ApprovalLayout::rowWidth / 2;
    return {width() / 2 + offset, height() - layout.margin - 44, ApprovalLayout::buttonWidth, 44};
  }
  bool disclosureFits() const {
    if (pin || !isVisible() || visibility() == QWindow::Minimized || !screen()) return false;
    const auto available = screen()->availableGeometry().size();
    if (width() > available.width() || height() > available.height()) return false;
    const auto area = layout.textArea(size());
    if (area.width() < ApprovalLayout::rowWidth || !area.isValid()) return false;
    QFont font;
    font.setPixelSize(layout.pixels);
    return area.contains(QFontMetrics(font).boundingRect(area, layout.flags, question));
  }
  void finish(bool accepted) {
    // Window managers may override size hints when the screen changes.
    // A hidden or clipped disclosure must never authorize a plugin.
    if (accepted && !disclosureFits()) accepted = false;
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
    f.setPixelSize(layout.pixels);
    p.setFont(f);
    const int offset = code.isNull() ? 0 : code.height() + 12;
    if (offset) p.drawImage((width() - code.width()) / 2, 24, code);
    const auto area = pin ? QRect(28, 24 + offset, width() - 56, height() - 110 - offset)
                          : layout.textArea(size());
    p.drawText(area, layout.flags, question);
    f.setPixelSize(18);
    p.setFont(f);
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
    if (!showPin) {
      // Never ask for approval if the complete question would be clipped.
      layout = ApprovalLayout::fit(question, screen()->availableGeometry().size());
      if (!layout.size.isValid()) return finish(false);
      setMinimumSize(layout.size);
      resize(layout.size);
      approval.start(45000);
    } else {
      layout = {};
      setMinimumSize({530, 248});
      resize(580, 260);
    }
    pin = showPin;
    allow = false;
    show();
    update();
    requestActivate();
  }
};

} // namespace Isolated
