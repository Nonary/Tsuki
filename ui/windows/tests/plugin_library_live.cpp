// Run via scripts/test-plugin-library.sh. Main.qml and its plugin/input paths are
// the shipping implementation. Only LAN discovery is replaced; do not contact PCs.
#include "../LauncherApplication.h"
#include <qt/paddevices.h>
#include "../clientbridge.h"
#include <qt/artwork.h>
#include "../launcherpreferences.h"
#include <qt/launcherscene.h>
#include "../launcherupdates.h"
#include <QQmlContext>
#include <QtQuickTest/quicktest.h>

using StreamingQt::Artwork;

class NoDiscovery : public QObject {
  Q_OBJECT
public:
  Q_INVOKABLE void scan() { emit finished(); }
signals:
  void candidate(QString endpoint, QString name);
  void finished();
};

class Probe : public QObject {
  Q_OBJECT
  LauncherApplication &application;
  QString repositoryDir = qEnvironmentVariable("STREAMING_FIXTURE_REPO");
  Client client{qEnvironmentVariable("STREAMING_FIXTURE_BACKEND")};
  NoDiscovery discovery;
  Artwork artwork{qEnvironmentVariable("STREAMING_FIXTURE_BACKEND")};
  QNetworkAccessManager network;
  LauncherUpdates updates{network, {}, "0.0.0", {}};
  StreamingQt::LauncherInput::PadDevices devices;
  StreamingQt::LauncherInput::PadRouter router;
  SDL_JoystickID padId = 0;
  SDL_Joystick *joystick = nullptr;

  bool poll(unsigned expected) {
    auto *window = application.launcher.data();
    if (!window || !window->isActive() || window->property("sessionOwnsInput").toBool()) return false;
    // Ignore physical controllers: this run belongs exclusively to its virtual device.
    for (const auto &sample : devices.samples()) {
      if (sample.id != padId) continue;
      if (sample.buttons != expected || QByteArray(sample.family) != "xbox") return false;
      router.update(window, {sample}, true);
      return true;
    }
    return false;
  }

public:
  explicit Probe(LauncherApplication &app) : application(app) {
    client.setAutoDiscovery(false);
  }
  ~Probe() override { disconnectPad(); }
  Q_INVOKABLE void targetWindow(QWindow *window) { application.launcher = window; }
  Q_INVOKABLE bool connectPad() {
    if (!application.launcher || joystick) return false;
    SDL_VirtualJoystickDesc desc;
    SDL_INIT_INTERFACE(&desc);
    desc.name = "Tsuki library test controller";
    desc.type = SDL_JOYSTICK_TYPE_GAMEPAD;
    desc.nbuttons = StreamingQt::LauncherInput::Count;
    padId = SDL_AttachVirtualJoystick(&desc);
    if (!padId) return false;
    char guid[33];
    SDL_GUIDToString(SDL_GetJoystickGUIDForID(padId), guid, sizeof(guid));
    const auto map = QByteArray(guid) + ",Library test controller,a:b0,b:b1,x:b2,y:b3,dpup:b4,dpdown:b5,dpleft:b6,dpright:b7,leftshoulder:b8,rightshoulder:b9,type:xboxone,";
    joystick = SDL_OpenJoystick(padId);
    if (!joystick || !SDL_SetGamepadMapping(padId, map.constData()) || !poll(0)) return false;
    application.launcher->setProperty("gamepadConnected", true);
    return true;
  }
  Q_INVOKABLE bool pressPad(const QString &name) {
    static const QStringList controls = {"south", "east", "west", "north", "up", "down", "left", "right", "l", "r"};
    const int index = controls.indexOf(name);
    return joystick && index >= 0 && SDL_SetJoystickVirtualButton(joystick, index, true)
        && poll(1u << index) && SDL_SetJoystickVirtualButton(joystick, index, false) && poll(0);
  }
  Q_INVOKABLE void disconnectPad() {
    if (joystick) SDL_CloseJoystick(joystick);
    if (padId) SDL_DetachVirtualJoystick(padId);
    joystick = nullptr;
    padId = 0;
    devices.suspend();
    router.update(application.launcher, {}, false);
    if (application.launcher) application.launcher->setProperty("gamepadConnected", false);
  }
  // Only the loopback server's fault/version controls are writable here; no UI
  // model, plugin state or bridge response is ever assigned by the test.
  Q_INVOKABLE bool fixture(const QString &flag, bool on) {
    if (flag != "current" && flag != "delay" && flag != "bad-signature") return false;
    QFile file(repositoryDir + '/' + flag);
    if (flag != "current" && !on) return !file.exists() || file.remove();
    return file.open(QIODevice::WriteOnly | QIODevice::Truncate) && file.write(on ? "2" : "1") == 1;
  }
public slots:
  void qmlEngineAvailable(QQmlEngine *engine) {
    auto directory = QFileInfo(qEnvironmentVariable("STREAMING_FIXTURE_BACKEND")).dir();
#ifdef Q_OS_WIN
    if (!directory.cd("UI")) qFatal("Missing UI directory in the Windows test package");
#endif
    // Theme tests run the native package scene with the disposable companion.
    const auto ui = StreamingQt::loadLauncherUi(QDir(directory.filePath("core-plugins")),
                                                qEnvironmentVariable("STREAMING_FIXTURE_BACKEND"), false);
    auto *prefs = new LauncherPreferences(*engine, ui.id);
    prefs->setParent(engine);
    prefs->setControllerFullscreen(false);
    auto *ctx = engine->rootContext();
    ctx->setContextProperty("live", this);
    ctx->setContextProperty("backend", &client);
    ctx->setContextProperty("discovery", &discovery);
    ctx->setContextProperty("artwork", &artwork);
    ctx->setContextProperty("prefs", prefs);
    ctx->setContextProperty("releaseCheck", &updates);
    ctx->setContextProperty("repositoryUrl", qEnvironmentVariable("STREAMING_FIXTURE_URL"));
  }
};

int main(int argc, char **argv) {
  if (qEnvironmentVariableIsEmpty("STREAMING_FIXTURE_REPO") || qEnvironmentVariableIsEmpty("STREAMING_FIXTURE_BACKEND") ||
      qEnvironmentVariableIsEmpty("STREAMING_FIXTURE_URL")) {
    qCritical("Run with scripts/test-plugin-library.sh and an isolated profile.");
    return 2;
  }
  LauncherApplication app(argc, argv);
  app.setOrganizationName("Tsuki-tests");
  app.setApplicationName("PluginLibraryLive");
#ifdef Q_OS_WIN
  // A fixture must never read or write the user's registry preferences.
  QSettings::setDefaultFormat(QSettings::IniFormat);
  QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, qEnvironmentVariable("STREAMING_FIXTURE_REPO"));
#endif
  Probe setup(app);
  return quick_test_main_with_setup(argc, argv, "plugin_library_live", nullptr, &setup);
}

#include "plugin_library_live.moc"
