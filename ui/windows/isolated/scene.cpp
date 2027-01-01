#include "scene.h"
#include "hostbridge.h"
#include <qt/launcherscene.h>
#include "display.h"
#include "sandbox.h"
#include "../clientbridge.h"
#include "../displayrates.h"
#include <QElapsedTimer>
#include <QEventLoop>
#include <QJsonDocument>
#include <QKeyEvent>
#include <QPainter>
#include <QProcess>
#include <QTimer>
#include <QtEndian>
#include <cstring>
#include <utility>

namespace Isolated {
struct SceneWindow::Impl {
  SceneWindow &window;
  QProcess process;
  QTimer deadline, refresh, saveDisplay;
  DisplaySettings display;
  QEventLoop startup;
  QElapsedTimer rate, action;
  QImage image;
  QByteArray pending;
  QSize outstanding;
  int messages = 0;
  const bool smoke;
  bool ready = false, broken = false, started = false, full = false, maximized = false;
  bool streaming = false, connected = false, stock = false, reportMode = false;
  QString controllerMode;
  HostBridge bridge;

  Impl(SceneWindow &w, Client &c, StreamingQt::Discovery &d, bool test)
      : window(w), smoke(test), bridge(c, d, &w, [this](const QJsonObject &msg) {
          if (started) send({{"kind", "rpc"}, {"body", msg}});
        }, test) {
    bridge.openBuiltIn = [this](bool plugins) { emit window.builtInRequested(plugins); };
    saveDisplay.setSingleShot(true);
    connect(&saveDisplay, &QTimer::timeout, &window, [this] { display.flush(); });
    deadline.setSingleShot(true);
    connect(&deadline, &QTimer::timeout, &window, [this] { fail("deadline"); });
    connect(&refresh, &QTimer::timeout, &window, [this] {
      if (window.isExposed()) requestFrame();
    });
    connect(&process, &QProcess::readyReadStandardError, &window, [this] {
      const auto diagnostics = process.readAllStandardError();
      if (smoke) qWarning() << "[launcher] worker" << diagnostics.left(2048);
    });
    connect(&process, &QProcess::readyReadStandardOutput, &window, [this] { read(); });
    connect(&process, &QProcess::finished, &window, [this](int code, QProcess::ExitStatus status) {
      bridge.revoke();
      if (image.isNull() || code || status != QProcess::NormalExit)
        fail("worker exited");
      else
        window.close();
    });
    connect(&c, &Client::videoStarting, &window, [this] { streaming = true; });
    connect(&c, &Client::streamConnected, &window, [this] { window.hide(); });
    connect(&c, &Client::videoFinished, &window, [this] {
      streaming = false;
      window.present();
    });
  }

  ~Impl() {
    process.disconnect(&window);
    display.flush();
    if (process.state() != QProcess::NotRunning) {
      process.closeWriteChannel();
      if (!process.waitForFinished(300)) {
        process.kill();
        process.waitForFinished(1000);
      }
    }
  }

  void fail(const char *reason) {
    if (broken) return;
    broken = true;
    bridge.revoke();
    qWarning("[launcher] Isolated scene stopped (%s)", reason);
    deadline.stop();
    refresh.stop();
    if (startup.isRunning()) startup.quit();
    else if (!image.isNull()) QCoreApplication::exit(1);
  }

  void send(const QJsonObject &message) {
    if (!started || broken) return;
    auto data = QJsonDocument(message).toJson(QJsonDocument::Compact) + '\n';
    if (data.size() > maxRequest || process.bytesToWrite() > 2 * maxRequest ||
        process.write(data) != data.size())
      fail("command too large or pipe closed");
  }

  void requestFrame() {
    if (!ready || outstanding.isValid() || broken) return;
    auto size = window.size().expandedTo({640, 360});
    if (size.width() > maxWidth || size.height() > maxHeight)
      size.scale(maxWidth, maxHeight, Qt::KeepAspectRatio);
    outstanding = size.expandedTo({640, 360});
    deadline.start(5000);
    send({{"kind", "frame"}, {"w", outstanding.width()}, {"h", outstanding.height()}});
  }

  bool control(const QJsonObject &m) {
    const auto kind = m.value("kind").toString();
    if (kind == "rpc" && m.value("body").isObject()) {
      bridge.handle(m.value("body").toObject());
    } else if ((kind == "fullscreen" || kind == "windowMode") && ready) {
      const auto mode = m.value("mode").toString();
      if (kind == "windowMode" && !LauncherDefaults::validMode(mode)) return false;
      // Accept one presentation request per recent local gesture. Never
      // disturb a trusted modal prompt or the viewer.
      if (action.isValid() && action.elapsed() < 1000 && window.isActive() && !streaming) {
        action.invalidate();
        // A preference change before the first connection can also change
        // the pending mode. Never re-arm it after attachment or F11.
        if (!controllerMode.isEmpty()) {
          const auto next = m.value("controllerMode").toString();
          controllerMode = LauncherDefaults::validMode(next) ? next : QString{};
        }
        if (kind == "fullscreen") full = !full;
        else {
          full = mode == "fullscreen";
          maximized = mode == "maximized";
        }
        window.present();
      }
    } else if (kind == "display" && ready) {
      display.update(m);
      if (!saveDisplay.isActive()) saveDisplay.start(1000);
    } else if (kind == "ready" && !ready) {
      ready = true;
      full = m.value("full").toBool();
      maximized = m.value("maximized").toBool();
      // Only the stock provider can declare a second startup mode, before
      // any device notification. No scene receives a synthetic gesture.
      const auto mode = m.value("controllerMode").toString();
      reportMode = stock && LauncherDefaults::validMode(mode);
      if (reportMode) controllerMode = mode;
      requestFrame();
    } else if (kind == "same" && outstanding.isValid() && !image.isNull()) {
      outstanding = {};
      deadline.stop();
    } else return false;
    return true;
  }

  void read() {
    if (broken) return;
    pending += process.readAllStandardOutput();
    if (pending.size() > 8 + maxWidth * maxHeight * 4 + maxReply)
      return fail("oversized response");
    qsizetype offset = 0;
    while (!broken && pending.size() - offset >= 8) {
      const auto *header = pending.constData() + offset;
      const auto w = qFromLittleEndian<quint32>(header);
      const auto h = qFromLittleEndian<quint32>(header + 4);
      // The child cannot choose an allocation size, stride or image format.
      if ((!w && (h == 0 || h > maxReply)) ||
          (w && (w > maxWidth || !h || h > maxHeight || QSize(int(w), int(h)) != outstanding)))
        return fail("invalid frame header");
      const qsizetype length = w ? w * h * 4 : h;
      if (pending.size() - offset < 8 + length) break;
      if (rate.elapsed() >= 1000) { rate.restart(); messages = 0; }
      if (++messages > 256) return fail("too many responses");
      if (!w) {
        auto m = QJsonDocument::fromJson(QByteArray::fromRawData(header + 8, length));
        if (!m.isObject() || !control(m.object())) return fail("invalid control message");
      } else {
        deadline.stop();
        if (image.size() != outstanding) image = QImage(outstanding, QImage::Format_RGB32);
        if (image.isNull()) return fail("invalid pixels");
        std::memcpy(image.bits(), header + 8, size_t(length));
        outstanding = {};
        if (startup.isRunning()) startup.quit();
        window.update();
      }
      offset += 8 + length;
    }
    pending.remove(0, offset);
  }
};

SceneWindow::SceneWindow(Client &client, StreamingQt::Discovery &discovery, bool smoke)
    : scene(std::make_unique<Impl>(*this, client, discovery, smoke)) {
  setTitle(tr("Tsuki · Sandboxed launcher · F9 for tools · F10 for built-in settings"));
  setMinimumSize({640, 360});
  resize(1280, 720);
}
SceneWindow::~SceneWindow() = default;

bool SceneWindow::open(const QDir &core, const QString &id) {
  auto &s = *scene;
  s.rate.start();
  if (!start(s.process, core, id, s.smoke)) return false;
  s.started = true;
  if (!s.smoke) {
    s.display.load(id);
    s.bridge.bindSceneSettings(id);
  }
  QJsonObject init{{"kind", "init"}, {"id", id}, {"state", s.bridge.initial()}, {"display", s.display.values()}};
  init.insert("rates", QJsonArray::fromVariantList(launcherDisplayRates()));
  const auto updateRates = [this] {
    scene->send({{"kind", "displayRates"}, {"rates", QJsonArray::fromVariantList(launcherDisplayRates())}});
  };
  const auto watch = [this, updateRates](QScreen *screen) {
    connect(screen, &QScreen::refreshRateChanged, this, updateRates);
  };
  for (auto *screen : QGuiApplication::screens()) watch(screen);
  connect(qGuiApp, &QGuiApplication::screenAdded, this, [watch, updateRates](QScreen *screen) {
    watch(screen);
    updateRates();
  });
  connect(qGuiApp, &QGuiApplication::screenRemoved, this, updateRates);
  s.stock = id == "core.launcher-ui";
  if (s.stock) {
    const auto layout = StreamingQt::requestLauncherLayout(launcherBackendPath());
    if (!layout.isEmpty()) init.insert("layout", QJsonObject::fromVariantMap(layout));
    setTitle(tr("Tsuki · Sandboxed launcher · F10 for built-in settings and updates"));
  }
  s.deadline.start(15000);
  s.send(init);
  if (!s.broken && s.image.isNull()) s.startup.exec();
  if (s.broken || s.image.isNull()) return false;
  qInfo().noquote() << "[launcher] isolated external" << id << "(launcher-ui/1)"
                    << s.image.size() << "RGB32";
  if (!s.smoke) s.refresh.start(33);
  return true;
}

void SceneWindow::present() {
  if (scene->full) showFullScreen();
  else if (scene->maximized) showMaximized();
  else showNormal();
  if (scene->reportMode)
    scene->send({{"kind", "presented"}, {"mode", scene->full ? "fullscreen" : scene->maximized ? "maximized" : "windowed"}});
  requestActivate();
}
bool SceneWindow::failed() const { return scene->broken; }
bool SceneWindow::sessionOwnsInput() const { return scene->streaming; }
bool SceneWindow::gamepadConnected() const { return scene->connected; }
void SceneWindow::setGamepadConnected(bool connected) {
  if (connected && !scene->controllerMode.isEmpty() && isActive() && isVisible() && !scene->streaming) {
    const auto mode = std::exchange(scene->controllerMode, {});
    const bool full = mode == "fullscreen", maximized = mode == "maximized";
    if (full != scene->full || maximized != scene->maximized) {
      scene->full = full;
      scene->maximized = maximized;
      present();
    }
  }
  scene->connected = connected;
  scene->send({{"kind", "gamepad"}, {"value", connected}});
}
QVariant SceneWindow::routePadButton(QVariant family, QVariant button) {
  scene->action.start();
  scene->send({{"kind", "button"}, {"family", family.toString()}, {"button", button.toString()}});
  return 0; // The child translates and delivers its own key event.
}
void SceneWindow::markPhysicalInput(QVariant method) {
  scene->send({{"kind", "physical"}, {"method", method.toString()}});
}
void SceneWindow::paintEvent(QPaintEvent *) {
  QPainter(this).drawImage(QRect(QPoint(), size()), scene->image);
}
bool SceneWindow::event(QEvent *event) {
  switch (event->type()) {
  case QEvent::KeyPress:
  case QEvent::KeyRelease: {
    auto *key = static_cast<QKeyEvent *>(event);
    if (key->key() == Qt::Key_F11) {
      if (key->type() == QEvent::KeyPress && !key->isAutoRepeat()) {
        scene->controllerMode.clear();
        scene->full = !scene->full;
        present();
      }
      return true;
    }
    if (event->type() == QEvent::KeyPress) scene->action.start();
    scene->send({{"kind", "key"}, {"pressed", event->type() == QEvent::KeyPress},
                 {"key", key->key()}, {"text", key->text().left(64)},
                 {"repeat", key->isAutoRepeat()}, {"mod", int(key->modifiers())}});
    return true;
  }
  case QEvent::MouseButtonPress:
  case QEvent::MouseButtonRelease:
  case QEvent::MouseButtonDblClick:
  case QEvent::MouseMove:
  case QEvent::Wheel: {
    auto *pointer = static_cast<QSinglePointEvent *>(event);
    auto at = pointer->position();
    QPoint angle;
    if (event->type() == QEvent::Wheel) angle = static_cast<QWheelEvent *>(event)->angleDelta();
    if (event->type() == QEvent::MouseButtonPress) scene->action.start();
    scene->send({{"kind", "pointer"}, {"event", int(event->type())},
                 {"x", at.x()/qMax(1, width())}, {"y", at.y()/qMax(1, height())},
                 {"button", int(pointer->button())}, {"buttons", int(pointer->buttons())},
                 {"mod", int(pointer->modifiers())}, {"dx", angle.x()}, {"dy", angle.y()}});
    return true;
  }
  default:
    return QRasterWindow::event(event);
  }
}
} // namespace Isolated
