#pragma once

#include "streamcontrols.h"
#include <qt/paddevices.h>
#include <QElapsedTimer>
#include <QGuiApplication>
#include <QPointer>
#include <algorithm>
#include <functional>

namespace Isolated {

// Local before playback. Only the host and this window have access to the
// rows. The scene keeps its separate controller layout and sharing actions.
class LauncherControllers final : public QObject {
  using Devices = StreamingQt::LauncherInput::PadDevices;
  using Samples = QVector<StreamingQt::LauncherInput::Sample>;
  using Info = StreamingQt::LauncherInput::PadInfo;
  using Row = StreamingQt::ViewerControl;
  QPointer<QWindow> launcher;
  Devices &devices;
  std::function<Samples()> current;
  QVector<Info> snapshot;
  StreamControls panel;
  QElapsedTimer refresh, pulse;
  bool focused = false;

  bool available() const {
    return launcher && launcher->isVisible() && !launcher->property("sessionOwnsInput").toBool() &&
           devices.inspectorAvailable();
  }
  bool sameOrder(const Samples &visible) const {
    return snapshot.size() == visible.size() &&
           std::equal(snapshot.cbegin(), snapshot.cend(), visible.cbegin(),
                      [](const Info &row, const auto &sample) { return row.id == sample.id; });
  }
  QList<Row> rows() const {
    QList<Row> result;
    for (const auto &info : snapshot) {
      Row row;
      row.kind = Row::Device;
      const int slot = int(result.size()) + 1;
      row.label = info.name.isEmpty() ? tr("Controller %1").arg(slot)
                                      : tr("P%1 · %2").arg(slot).arg(info.name);
      row.owner = info.details.isEmpty() ? tr("Connected") : info.details;
      row.choices << info.power;
      row.identify = info.identify;
      result.append(std::move(row));
    }
    if (result.isEmpty()) {
      Row empty;
      empty.kind = Row::Device;
      empty.label = tr("No active controllers");
      empty.owner = tr("Enable a controller or connect one, then reopen this window.");
      empty.choices << QStringLiteral("—");
      result.append(empty);
    }
    return result;
  }
  bool identify(int index) {
    if (!available() || !panel.isActive() || QGuiApplication::focusWindow() != &panel ||
        index < 0 || index >= snapshot.size() || (pulse.isValid() && pulse.elapsed() < 400)) return false;
    const auto visible = current();
    if (!sameOrder(visible) || !devices.identify(snapshot.at(index), visible)) return false;
    pulse.start();
    return true;
  }
  void open(const Samples &visible) {
    if (!available() || panel.isVisible() || QGuiApplication::focusWindow() != launcher ||
        !launcher->isActive()) return;
    snapshot = devices.inspect(visible);
    if (!sameOrder(visible)) return;
    refresh.start();
    panel.inspect(rows(), [this](int index) { return identify(index); });
  }
  bool eventFilter(QObject *target, QEvent *event) override {
    if (target != launcher || !available() ||
        (event->type() != QEvent::ShortcutOverride && event->type() != QEvent::KeyPress)) return false;
    const auto *key = static_cast<QKeyEvent *>(event);
    if (key->key() != Qt::Key_I ||
        key->modifiers() != (Qt::ControlModifier | Qt::AltModifier | Qt::ShiftModifier)) return false;
    event->accept();
    if (event->type() == QEvent::KeyPress && !key->isAutoRepeat()) open(current());
    return true;
  }

public:
  LauncherControllers(QWindow *parent, Devices &source, std::function<Samples()> read)
      : launcher(parent), devices(source), current(std::move(read)) {
    if (launcher) launcher->installEventFilter(this);
    panel.setTransientParent(parent);
    panel.setModality(Qt::WindowModal);
    panel.setTitle(tr("Tsuki — Controllers"));
    panel.setObjectName("launcherControllers");
    connect(qGuiApp, &QGuiApplication::focusWindowChanged, this, [this](QWindow *now) {
      if (focused && !owns(now)) dismiss();
      focused = owns(now);
    });
    connect(&panel, &QWindow::visibleChanged, this, [this](bool visible) {
      if (!visible) {
        focused = false;
        devices.stopIdentify();
        snapshot.clear();
      }
    });
  }
  ~LauncherControllers() override { dismiss(); }
  bool owns(QWindow *focus) const { return focus == &panel; }
  void dismiss() { panel.dismiss(); }

  // Return true while a shortcut or a focus transition consumes the report.
  bool update(QWindow *focus, const Samples &visible, bool enabled) {
    if (panel.isVisible()) {
      if (!enabled || !available() || !sameOrder(visible)) {
        dismiss();
        return true;
      }
      if (refresh.elapsed() >= 2000) {
        const auto next = devices.inspect(visible);
        if (next.size() != snapshot.size() ||
            !std::equal(snapshot.cbegin(), snapshot.cend(), next.cbegin(),
                        [](const Info &a, const Info &b) { return a.attachment == b.attachment; })) {
          dismiss();
          return true;
        }
        snapshot = next;
        panel.refreshInspection(rows());
        refresh.restart();
      }
      return !owns(focus);
    }
    if (enabled && focus == launcher && devices.inspectorPressed(visible)) {
      open(visible);
      return true;
    }
    return owns(focus);
  }
};

} // namespace Isolated
