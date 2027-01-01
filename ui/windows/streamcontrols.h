#pragma once
#include <qt/viewer.h>
#include <QKeyEvent>
#include <QMouseEvent>
#include <QPainter>
#include <QRasterWindow>
#include <QScreen>
#include <QWheelEvent>
#include <functional>
#include <utility>

namespace Isolated {

// A separate launcher window. The scene receives neither the field catalog
// nor user selections. Confirmation is owned by the existing trusted prompt.
class StreamControls final : public QRasterWindow {
  Q_OBJECT
  QList<StreamingQt::ViewerControl> rows;
  StreamingQt::ViewerHost::Selection answer;
  std::function<bool(int)> identify;
  QString feedback;
  int selected = 0, offset = 0, first = 0;

  bool deviceList() const {
    return !rows.isEmpty() && rows.first().kind == StreamingQt::ViewerControl::Device;
  }
  bool stacked() const { return deviceList() && width() < 520; }
  int margin() const { return width() < 520 ? 12 : 20; }
  int rowHeight() const { return stacked() ? 58 : height() < 440 ? 36 : 46; }
  // Keep the selected pad's power and sharing status visible at every size.
  int top() const { return height() < 360 && !deviceList() ? 43 : 67; }
  int count() const { return qMax(1, (height() - top() - 70) / rowHeight()); }
  QRect rowRect(int i) const {
    return {margin(), top() + rowHeight() * (i - first), width() - margin() * 2, rowHeight() - 3};
  }
  QRect button(bool apply) const {
    const int w = (width() - 2 * margin() - 8) / 2;
    return {margin() + (apply ? w + 8 : 0), height() - 52, w, 40};
  }
  void keepVisible() {
    first = qBound(qMax(0, selected + 1 - count()), first, selected);
    first = qMin(first, qMax(0, int(rows.size()) - count()));
  }
  void pick(int index) {
    if (rows.isEmpty()) return;
    feedback.clear();
    selected = qBound(0, index, int(rows.size()) - 1);
    offset = rows.at(selected).selected;
    keepVisible();
    update();
  }
  void change(int delta) {
    if (rows.isEmpty()) return;
    offset = qBound(0, offset + delta, rows.at(selected).last);
    update();
  }
  void finish(bool proceed) {
    if (!answer) return;
    if (proceed) {
      if (!isVisible() || !isActive()) return;
      if (identify) {
        if (rows.at(selected).identify) {
          feedback = identify(selected) ? tr("Sent a short vibration") : tr("Could not vibrate this controller");
          update();
        }
        return;
      }
      if (!rows.at(selected).allows(offset)) return;
    }
    auto reply = std::exchange(answer, {});
    dismiss();
    reply(proceed ? selected : -1, offset);
  }
  void resizeEvent(QResizeEvent *event) override {
    QRasterWindow::resizeEvent(event);
    keepVisible();
  }
  void paintEvent(QPaintEvent *) override {
    QPainter p(this);
    p.fillRect(QRect(QPoint(), size()), QColor("#192331"));
    if (rows.isEmpty()) return;
    p.setRenderHint(QPainter::Antialiasing);
    const auto text = [&](QRect area, const QString &content, const QColor &color,
                          int pixels, bool bold = false, Qt::Alignment align = Qt::AlignLeft) {
      QFont font;
      font.setPixelSize(pixels);
      font.setBold(bold);
      p.setFont(font);
      p.setPen(color);
      p.drawText(area, align | Qt::AlignVCenter,
                 p.fontMetrics().elidedText(content, Qt::ElideRight, area.width()));
    };
    const QColor white("#f5f9ff"), dim("#b2c4da"), accent("#7be2d6");
    const auto &item = rows.at(selected);
    text({margin(), 6, width() - 2 * margin() - 72, 32},
         deviceList() ? tr("Controllers") : tr("Stream controls"), white, 21, true);
    text({width() - margin() - 72, 6, 72, 32},
         tr("%1 of %2").arg(selected + 1).arg(rows.size()), dim, 14, false, Qt::AlignRight);
    if (top() > 45)
      text({margin(), 36, width() - margin() * 2, 23},
           !feedback.isEmpty() ? feedback : item.owner.isEmpty() ? tr("Current game") : item.owner,
           dim, stacked() ? 13 : 14);
    for (int i = first; i < rows.size() && i < first + count(); ++i) {
      const bool current = selected == i;
      const auto &row = rows.at(i);
      const int value = current ? offset : row.selected;
      const auto rect = rowRect(i);
      p.setPen(Qt::NoPen);
      p.setBrush(current ? QColor("#304b67") : QColor("#213043"));
      p.drawRoundedRect(rect, 5, 5);
      const int pixels = width() < 520 ? 14 : 16;
      const int right = qMin(rect.width() / 2, 220);
      const auto label = stacked() ? rect.adjusted(10, 0, -10, -rect.height() / 2)
                                   : rect.adjusted(10, 0, -right, 0);
      text(label, row.label, white, pixels, current);
      if (row.kind == StreamingQt::ViewerControl::Guide) {
        text(rect.adjusted(rect.width() - right, 0, -10, 0), tr("Once"), accent,
             pixels, false, Qt::AlignCenter);
        continue;
      }
      const auto choices = stacked() ? rect.adjusted(0, rect.height() / 2, 0, 0)
                                     : rect.adjusted(rect.width() - right, 0, 0, 0);
      const int inset = identify ? 8 : 30;
      text(choices.adjusted(inset, 0, -inset, 0), row.value(value),
           current ? accent : dim, pixels, current, Qt::AlignCenter);
      if (current) {
        if (value > 0)
          text(choices.adjusted(6, 0, 0, 0), QStringLiteral("‹"), white, 24);
        if (value < row.last)
          text(choices.adjusted(0, 0, -10, 0), QStringLiteral("›"), white, 24, false, Qt::AlignRight);
      }
    }
    const auto action = identify ? (item.identify ? tr("Identify") : tr("No vibration"))
                       : item.kind == StreamingQt::ViewerControl::Controllers ? tr("Open") : tr("Review change");
    for (bool apply : {false, true}) {
      const auto rect = button(apply);
      const bool ready = apply && (identify ? item.identify : item.allows(offset));
      p.setPen(Qt::NoPen);
      p.setBrush(ready ? accent : QColor("#35465a"));
      p.drawRoundedRect(rect, 6, 6);
      text(rect.adjusted(6, 0, -6, 0), apply ? action : tr("Close"),
           ready ? QColor("#102129") : apply ? dim : white, 15, true, Qt::AlignCenter);
    }
  }
  void keyPressEvent(QKeyEvent *event) override {
    switch (event->key()) {
    case Qt::Key_Escape: finish(false); break;
    case Qt::Key_Return: case Qt::Key_Enter: case Qt::Key_Space:
      if (!event->isAutoRepeat()) finish(true);
      break;
    case Qt::Key_Down: pick(selected + 1); break;
    case Qt::Key_Up: pick(selected - 1); break;
    case Qt::Key_Left: change(-1); break;
    case Qt::Key_Right: change(1); break;
    case Qt::Key_PageDown: change(-10); break;
    case Qt::Key_PageUp: change(10); break;
    default: return;
    }
    event->accept();
  }
  void mousePressEvent(QMouseEvent *event) override {
    if (!answer || event->button() != Qt::LeftButton) return;
    const auto point = event->position().toPoint();
    for (bool apply : {false, true})
      if (button(apply).contains(point)) return finish(apply);
    for (int i = first; i < rows.size() && i < first + count(); ++i) {
      const auto rect = rowRect(i);
      if (!rect.contains(point)) continue;
      if (i != selected) pick(i);
      if (stacked()) {
        if (point.y() >= rect.top() + rect.height() / 2)
          change(point.x() >= rect.center().x() ? 1 : -1);
        return;
      }
      const int right = qMin(rect.width() / 2, 220);
      if (point.x() > rect.right() - right)
        change(point.x() >= rect.right() - right / 2 ? 1 : -1);
      return;
    }
  }
  void wheelEvent(QWheelEvent *event) override {
    if (event->angleDelta().y()) pick(selected + (event->angleDelta().y() > 0 ? -1 : 1));
  }
  void closeEvent(QCloseEvent *) override { finish(false); }

public:
  StreamControls() {
    setFlags(Qt::Dialog | Qt::WindowTitleHint | Qt::WindowCloseButtonHint);
    setObjectName("viewerControls");
    setTitle(tr("Tsuki — Stream controls"));
  }
  Q_INVOKABLE QVariant routePadButton(QVariant, QVariant button) {
    const auto name = button.toString();
    if (name == "south") return int(Qt::Key_Return);
    if (name == "east") return int(Qt::Key_Escape);
    if (name == "up") return int(Qt::Key_Up);
    if (name == "down") return int(Qt::Key_Down);
    if (name == "left") return int(Qt::Key_Left);
    if (name == "right") return int(Qt::Key_Right);
    if (name == "l") return int(Qt::Key_PageDown);
    if (name == "r") return int(Qt::Key_PageUp);
    return 0;
  }
  void choose(QList<StreamingQt::ViewerControl> controls, StreamingQt::ViewerHost::Selection reply) {
    if (answer || controls.isEmpty() || !screen()) return reply(-1, -1);
    const QSize available = screen()->availableGeometry().size();
    if (available.width() < 320 || available.height() < 200) return reply(-1, -1);
    rows = std::move(controls);
    answer = std::move(reply);
    resize(QSize(690, qMin(670, 144 + int(rows.size()) * 46)).boundedTo(available));
    pick(0);
    show();
    update();
    requestActivate();
  }
  // The local controller list has one direct, repeatable action. It never
  // creates a command for the paired viewer or the launcher scene.
  void inspect(QList<StreamingQt::ViewerControl> controls, std::function<bool(int)> pulse) {
    if (answer || !pulse) return;
    identify = std::move(pulse);
    choose(std::move(controls), [](int, int) {});
    if (!answer) identify = {};
  }
  void refreshInspection(QList<StreamingQt::ViewerControl> controls) {
    if (!identify || controls.size() != rows.size()) return;
    rows = std::move(controls);
    pick(selected);
  }
  void dismiss() {
    answer = {};
    identify = {};
    feedback.clear();
    rows.clear();
    hide();
  }
};
} // namespace Isolated
