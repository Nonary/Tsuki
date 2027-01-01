#include "scene.h"
#include "workerbridge.h"
#include "../launcherpreferences.h"
#include "../launcherupdates.h"
#include <QGuiApplication>
#ifdef Q_OS_WIN
#include <QFontDatabase>
#include <QFile>
#endif
#include <QJsonDocument>
#include <QMetaProperty>
#include <QKeyEvent>
#include <QQuickWindow>
#include <QQuickItem>
#include <QResource>
#include "process.h"
#include <QTimer>
#include <QtEndian>
#include <cstdlib>

namespace Isolated {
namespace {
// stdout carries either a pair of little-endian dimensions followed by RGB32
// pixels, or zero followed by a byte length and a compact JSON object.
void packet(quint32 w, quint32 h, const char *data, qsizetype size) {
  const quint32 header[2] = {qToLittleEndian(w), qToLittleEndian(h)};
  output(reinterpret_cast<const char *>(header), sizeof header);
  output(data, size);
}

void send(const QJsonObject &m) {
  const auto data = QJsonDocument(m).toJson(QJsonDocument::Compact);
  if (data.size() > maxReply) std::_Exit(1);
  packet(0, quint32(data.size()), data.constData(), data.size());
}

void deliverInput(QQuickWindow &window, const QJsonObject &m) {
  const auto kind = m["kind"].toString();
  auto mods = Qt::KeyboardModifiers(m["mod"].toInt());
  if (kind == "key") {
    QKeyEvent event(m["pressed"].toBool() ? QEvent::KeyPress : QEvent::KeyRelease,
                    m["key"].toInt(), mods, m["text"].toString(), m["repeat"].toBool());
    QCoreApplication::sendEvent(&window, &event);
  } else if (kind == "pointer") {
    const QPointF at(window.width() * m["x"].toDouble(), window.height() * m["y"].toDouble());
    const auto type = QEvent::Type(m["event"].toInt());
    auto buttons = Qt::MouseButtons(m["buttons"].toInt());
    if (type == QEvent::Wheel) {
      QWheelEvent event(at, at, {}, QPoint(m["dx"].toInt(), m["dy"].toInt()),
                        buttons, mods, Qt::NoScrollPhase, false);
      QCoreApplication::sendEvent(&window, &event);
    } else {
      QMouseEvent event(type, at, at, Qt::MouseButton(m["button"].toInt()), buttons, mods);
      QCoreApplication::sendEvent(&window, &event);
    }
  } else if (kind == "physical") {
    QMetaObject::invokeMethod(&window, "markPhysicalInput", Q_ARG(QVariant, m["method"].toVariant()));
  } else if (kind == "gamepad") {
    window.setProperty("gamepadConnected", m["value"].toBool());
  } else if (kind == "button") {
    QVariant key;
    QMetaObject::invokeMethod(&window, "routePadButton", Q_RETURN_ARG(QVariant, key),
                              Q_ARG(QVariant, m["family"].toVariant()),
                              Q_ARG(QVariant, m["button"].toVariant()));
    if (int code = key.toInt()) {
      const QPointer<QObject> origin(window.activeFocusItem());
      QKeyEvent press(QEvent::KeyPress, code, Qt::NoModifier);
      QCoreApplication::sendEvent(&window, &press);
      if (origin && origin == window.activeFocusItem()) {
        QKeyEvent release(QEvent::KeyRelease, code, Qt::NoModifier);
        QCoreApplication::sendEvent(&window, &release);
      }
    }
  }
}
} // namespace

int runWorker(int argc, char **argv) {
  // This internal entry point never takes paths. The host selects the
  // executable and installs the sandbox before the first RCC or QML import.
  if (!confined()) return 1;
  const bool smoke = argc == 3 && QByteArray(argv[2]) == "--smoke";
  QGuiApplication app(argc, argv);
#ifdef Q_OS_WIN
  // Resolve the bundled face before the scene can register any resources.
  QFile face(QStringLiteral(":/streaming-settings/assets/Inter.ttf"));
  if (!face.open(QIODevice::ReadOnly)) return 1;
  const int font = QFontDatabase::addApplicationFontFromData(face.readAll());
  if (font < 0 || !QFontDatabase::applicationFontFamilies(font).contains(QStringLiteral("Inter"))) return 1;
  QGuiApplication::setFont(QFont(QStringLiteral("Inter")));
#endif
#ifdef Q_OS_MACOS
  // Register a sized file in this worker's private container. Qt's pointer
  // overload cannot check the supplied RCC against its transport length.
  QTemporaryFile resource;
  const auto scene = sceneBytes();
  if (QGuiApplication::platformName() != "offscreen" || scene.isEmpty() ||
      !resource.open() || resource.write(scene) != scene.size() || !resource.flush() ||
      !QResource::registerResource(resource.fileName()) ||
      !QFile::exists(":/Main.qml")) return 1;
#else
  const auto path = sceneFile();
  if (path.isEmpty() || !QResource::registerResource(path) || !QFile::exists(":/Main.qml")) return 1;
#endif
  WorkerBridge bridge([](const auto &m) { send({{"kind", "rpc"}, {"body", m}}); });
  QNetworkAccessManager net;
  LauncherUpdates updates(net, {}, QStringLiteral(TSUKI_VERSION), {}, [](const QUrl &) { return false; });
  // Older launcher RCCs import the original public UI module. Forward
  // only that URI to the bundled QML types inside this confined process.
  qmlRegisterModule("Moonlight.Ui", 1, 0);
  qmlRegisterModuleImport("Moonlight.Ui", QQmlModuleImportModuleAny,
                          "Streaming.Ui", QQmlModuleImportLatest);
  QQmlApplicationEngine engine;
  bridge.install(engine);
  QObject::connect(&engine, &QQmlEngine::exit, &app, &QCoreApplication::exit);
  QPointer<QQuickWindow> window;
  QPointer<LauncherPreferences> preferences;
  QImage previous;
  QTimer displayWatcher;
  QByteArray pending;
  auto handle = [&](const QJsonObject &m) {
    const auto kind = m["kind"].toString();
    if (kind == "init" && !window) {
      bridge.receive(m["state"].toObject());
      preferences = new LauncherPreferences(engine, m["id"].toString(), LauncherDefaults::load(), true);
      preferences->setParent(&engine);
      preferences->setSceneRates(m["rates"].toArray().toVariantList());
      const auto display = m["display"].toObject();
      if (display["reducedMotion"].isBool()) bridge.setReducedMotion(display["reducedMotion"].toBool());
      if (display["language"].isString()) preferences->setLanguage(display["language"].toString());
      if (display["displayMode"].isString()) preferences->setDisplayMode(display["displayMode"].toString());
      if (display["controllerFullscreen"].isBool())
        preferences->setControllerFullscreen(display["controllerFullscreen"].toBool());
      QVariantMap initial{{"launcherPreferences", QVariant::fromValue(preferences.data())},
                          {"launcherUpdates", QVariant::fromValue(&updates)},
                          {"cliRequest", QVariantMap{}}};
      if (!m["layout"].toObject().isEmpty())
        initial.insert("launcherLayout", m["layout"].toObject().toVariantMap());
      engine.setInitialProperties(initial);
      engine.load(QUrl(QStringLiteral("qrc:/Main.qml")));
      window = qobject_cast<QQuickWindow *>(engine.rootObjects().value(0));
      if (!window) return app.exit(1);
      // Some launcher-ui/1 scenes expose the interface percentage as an
      // integer property named size. Never change a window's QSize geometry.
      const auto *meta = window->metaObject();
      auto scale = meta->property(meta->indexOfProperty("size"));
      if (scale.typeId() != QMetaType::Int || !scale.isWritable()) scale = {};
      if (scale.isValid() && display.contains("size"))
        scale.write(window, display["size"].toInt());
      const auto snapshot = [&, scale, preferences] {
        QJsonObject values{{"kind", "display"}, {"reducedMotion", bridge.reducedMotion()},
                           {"displayMode", preferences->displayMode()},
                           {"controllerFullscreen", preferences->controllerFullscreen()},
                           {"language", preferences->language()}};
        if (scale.isValid()) values.insert("size", scale.read(window).toInt());
        return values;
      };
      QObject::connect(&displayWatcher, &QTimer::timeout, window, [snapshot, last = snapshot()]() mutable {
        const auto next = snapshot();
        if (next != last) {
          last = next;
          send(next);
        }
      });
      if (!smoke) displayWatcher.start(150);
      window->requestActivate();
      QTimer::singleShot(smoke ? 550 : 0, window, [&] {
        if (smoke) {
          QVariant result;
          if (!QMetaObject::invokeMethod(window, "smokeShelf", Q_RETURN_ARG(QVariant, result))
              || !result.toBool()) return app.exit(2);
          qInfo() << "[launcher] isolated smokeShelf passed";
        }
        const bool full = window->visibility() == QWindow::FullScreen;
        const bool maximized = window->visibility() == QWindow::Maximized;
        QJsonObject ready{{"kind", "ready"}, {"full", full}, {"maximized", maximized}};
        const auto controllerMode = window->property("controllerWindowMode").toString();
        const bool hosted = preferences->uiProviderId() == "core.launcher-ui" &&
            LauncherDefaults::validMode(controllerMode) &&
            window->setProperty("hostWindowMode", full ? "fullscreen" : maximized ? "maximized" : "windowed");
        if (hosted) ready.insert("controllerMode", controllerMode);
        // The visible host implements fullscreen. Keep the offscreen window
        // resizable instead of letting Qt fix it to its synthetic screen.
        if (full || maximized) window->showNormal();
        send(ready);
        if (hosted) {
          QObject::connect(&bridge, &WorkerBridge::windowModeRequested, window, [window](const QString &mode) {
            if (LauncherDefaults::validMode(mode))
              send({{"kind", "windowMode"}, {"mode", mode},
                    {"controllerMode", window->property("controllerWindowMode").toString()}});
          });
          return;
        }
        QObject::connect(preferences, &LauncherPreferences::displayModeChanged, window, [preferences] {
          send({{"kind", "windowMode"}, {"mode", preferences->displayMode()}});
        });
      });
    } else if (kind == "presented" && window) {
      window->setProperty("hostWindowMode", m["mode"].toString());
    } else if (kind == "displayRates" && preferences) {
      preferences->setSceneRates(m["rates"].toArray().toVariantList());
    } else if (kind == "rpc") {
      bridge.receive(m["body"].toObject());
    } else if (!window) {
      app.exit(1);
    } else if (kind == "frame") {
      const QSize size(m["w"].toInt(), m["h"].toInt());
      if (size.isEmpty() || size.width() > maxWidth || size.height() > maxHeight)
        return app.exit(1);
      if (!window->isVisible()) return send({{"kind", "same"}});
      auto capture = [&, size] {
        QImage image = window->grabWindow().convertToFormat(QImage::Format_RGB32);
        if (image.size() != size || image.bytesPerLine() != size.width() * 4)
          return app.exit(1);
        if (image == previous) return send({{"kind", "same"}});
        packet(size.width(), size.height(), reinterpret_cast<const char *>(image.constBits()),
               image.sizeInBytes());
        previous = std::move(image);
      };
      // A scene's own fullscreen action would otherwise resize the worker
      // to Qt's synthetic screen and violate the host's requested extent.
      const bool toggle = window->visibility() == QWindow::FullScreen;
      const bool maximize = window->visibility() == QWindow::Maximized;
      if (toggle || maximize) {
        window->showNormal();
        if (toggle) send({{"kind", "fullscreen"}});
        else send({{"kind", "windowMode"}, {"mode", "maximized"}});
      }
      if (!toggle && !maximize && window->size() == size) capture();
      else {
        window->resize(size);
        QTimer::singleShot(0, window, capture);
      }
    } else {
      deliverInput(*window, m);
    }
  };
  WorkerInput input([&](QByteArray data) {
    if (data.isEmpty()) return app.exit(0);
    pending.append(data);
    qsizetype end;
    while ((end = pending.indexOf('\n')) != -1) {
      if (end > maxRequest) return app.exit(1);
      auto message = QJsonDocument::fromJson(pending.left(end));
      pending.remove(0, end + 1);
      if (!message.isObject()) return app.exit(1);
      handle(message.object());
    }
    if (pending.size() > maxRequest) app.exit(1);
  });
  return app.exec();
}
} // namespace Isolated
