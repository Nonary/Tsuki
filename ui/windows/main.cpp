#include <qt/artwork.h>
#include "clientbridge.h"
#include "clirequest.h"
#include <qt/discovery.h>
#include <qt/paddevices.h>
#include <qt/controllerpolicy.h>
#include "LauncherApplication.h"
#include "launcherpreferences.h"
#include "launcherupdates.h"
#ifdef Q_OS_WIN
#include "installerpreferences.h"
#endif
#include "../../sdk/client/qt/coreupdates.h"
using StreamingQt::CoreUpdates;
#include <qt/launcherscene.h>
#include "pluginsettingshost.h"
#include <qt/pluginsandbox.h>
#include <QFileInfo>
#include <QGuiApplication>
#include <QIcon>
#include <QProcess>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QSettings>
#include <QShortcut>
#include <QSysInfo>
#include <QTemporaryDir>
#include <QTimer>
#include <QWindow>
#include <functional>
#include <memory>
#include "launcherbroker.h"
#include "launchercontrollers.h"
#include "viewerhost.h"
#if defined(Q_OS_LINUX) || defined(Q_OS_MACOS) || defined(TSUKI_ISOLATED_WINDOWS_LAUNCHER)
#include "isolated/scene.h"
#include "isolated/launchertools.h"
#endif

using StreamingQt::Artwork;
using StreamingQt::Discovery;
using StreamingQt::LauncherPlugins;

#ifndef TSUKI_UPDATE_REPO
#define TSUKI_UPDATE_REPO "Nonary/Tsuki"
#endif

static int runLauncher(LauncherApplication &a, Client &c, const QString &backend = {}, bool smoke = false,
                       std::function<void()> openTools = {}) {
  StreamingQt::LauncherInput::PadDevices devices(coreSandboxActive() ? QString{} : backend);
  StreamingQt::LauncherInput::PadRouter router;
  StreamingQt::LauncherInput::ControllerTopology topology;
#if defined(Q_OS_LINUX) || defined(Q_OS_WIN)
  StreamingQt::LauncherInput::ControllerPolicy order(smoke ? QString{} : launcherBackendPath());
#else
  StreamingQt::LauncherInput::ControllerPolicy order(QString{});
#endif
  if (coreSandboxActive() && !backend.isEmpty()) {
    QProcess policy;
    policy.setProcessChannelMode(QProcess::ForwardedErrorChannel);
    policy.start(backend, {"plugins", "launcher-input"});
    policy.write("launcher-input/1\n");
    policy.closeWriteChannel();
    if (!policy.waitForFinished(8000) || policy.exitStatus() != QProcess::NormalExit ||
        policy.exitCode() || policy.bytesAvailable() != StreamingQt::LauncherInput::Count ||
        !router.setMapping(policy.readAllStandardOutput()))
      qWarning("Using bundled launcher input mapping");
  }
  QTimer pad;
  Isolated::LauncherControllers inspection(a.launcher, devices, [&] {
    if (a.property("controllerPolicyChanged").toBool()) return QVector<StreamingQt::LauncherInput::Sample>{};
    return order.filter(devices.samples());
  });

  QObject::connect(&pad, &QTimer::timeout, [&] {
    auto *focus = a.focusWindow();
    auto *window = a.settings && a.settings == focus ? a.settings.data() : a.launcher.data();
    if (focus && focus->transientParent() == a.launcher &&
        focus->objectName() == "isolatedLauncherConfirmation")
      window = focus;
    // Only a native viewer window can acquire the controller during
    // playback. A scene-provided object name never authorizes input.
    const bool viewerWindow = focus && !inspection.owns(focus) &&
        ((qobject_cast<Isolated::Confirmation *>(focus) && focus->objectName() == "viewerConfirmation") ||
         qobject_cast<Isolated::StreamControls *>(focus));
    if (viewerWindow || inspection.owns(focus)) window = focus;
    const bool enabled = window && focus == window && window->isActive() &&
                         window->isVisible() && a.launcher &&
                         (viewerWindow || !a.launcher->property("sessionOwnsInput").toBool());
    if (!enabled)
      devices.suspend();
    if (a.property("controllerPolicyChanged").toBool()) {
      a.setProperty("controllerPolicyChanged", false);
      order.refresh();
    }
    QVector<StreamingQt::LauncherInput::Sample> samples;
    if (enabled) {
      const auto raw = devices.samples();
      if (topology.changed(raw)) c.controllerTopologyChanged();
      samples = order.filter(raw);
    }
    if (enabled && openTools && window == a.launcher &&
        devices.localShortcut(samples) == StreamingQt::LauncherInput::LocalShortcut::Tools) {
      router.update(nullptr, {}, false);
      openTools();
      return;
    }
    if (inspection.update(focus, samples, enabled)) {
      router.update(nullptr, {}, false);
      return;
    }
    // Suspending polling (e.g. during playback) isn't a disconnect.
    if (enabled && window->property("gamepadConnected").toBool() != !samples.isEmpty())
      window->setProperty("gamepadConnected", !samples.isEmpty());
    router.update(window, samples, enabled, devices.action());
  });
  QObject::connect(&c, &Client::streamConnected, &pad, [&] {
    inspection.dismiss();
    devices.releaseForPlayback();
    router.update(a.launcher, {}, false);
  });
  pad.start(16);
  return a.exec();
}

int main(int argc, char **argv) {
  // Keep the launch grant out of unrelated helpers and plugin processes.
  const auto grant = qgetenv("STREAMING_LAUNCH_V1");
  qunsetenv("STREAMING_LAUNCH_V1");
  // The console controls provide custom backgrounds and delegates.
  if (qEnvironmentVariableIsEmpty("QT_QUICK_CONTROLS_STYLE"))
    qputenv("QT_QUICK_CONTROLS_STYLE", "Basic");
  QCoreApplication::setOrganizationName("Tsuki");
  QCoreApplication::setApplicationName("Tsuki");
#if defined(Q_OS_LINUX) || defined(Q_OS_MACOS) || defined(TSUKI_ISOLATED_WINDOWS_LAUNCHER)
  if (argc >= 2 && QByteArray(argv[1]) == "--isolated-scene") {
    Q_CLEANUP_RESOURCE(ui);
    return Isolated::runWorker(argc, argv);
  }
#endif
  const bool nativeSmoke = argc == 2 && QByteArray(argv[1]) == "--smoke-test-native";
  const bool recoverySmoke = argc == 2 && QByteArray(argv[1]) == "--smoke-test-bundled";
  const bool smoke = recoverySmoke || nativeSmoke || (argc == 2 && QByteArray(argv[1]) == "--smoke-test");
  // Loading the real scene normally restores the remembered host and starts
  // discovery. A packaging check must not use or change the user's profile.
  std::unique_ptr<QTemporaryDir> smokeProfile;
  if (smoke) {
    smokeProfile = std::make_unique<QTemporaryDir>();
    if (!smokeProfile->isValid())
      return 1;
    QSettings::setDefaultFormat(QSettings::IniFormat);
    for (auto scope : {QSettings::UserScope, QSettings::SystemScope})
      QSettings::setPath(QSettings::IniFormat, scope, smokeProfile->path());
    if (nativeSmoke) QSettings().setValue(coreSandboxKey, false);
  }
  // Create the optional local filter namespace before Qt starts threads.
  const bool internalTest = (argc == 3 && QByteArray(argv[1]) == "--test-artwork") ||
                            (argc == 2 && QByteArray(argv[1]) == "--test-settings");
#ifdef Q_OS_WIN
  QString portableData;
  if (!smoke && !internalTest && !TsukiSetup::configureLauncher(portableData)) {
    qCritical("Tsuki needs a writable data folder next to portable.dat.");
    return 1;
  }
#endif
  if (!initializePluginRuntime(smoke || internalTest)) return 1;
  LauncherApplication a(argc, argv);
  a.setApplicationDisplayName("Tsuki");
  a.setWindowIcon(QIcon(":/streaming-settings/assets/tsuki.png"));
#ifdef Q_OS_LINUX
  // Wayland looks up the taskbar icon using the installed desktop file ID.
  a.setDesktopFileName(QStringLiteral("io.github.Nonary.Tsuki"));
#endif
  const auto commandLine = a.arguments().mid(1);

  Discovery discovery(launcherBackendPath());
  // The built-in launcher also owns viewer consent. This trusted prompt
  // does not depend on a separate process for third-party QML scenes.
  Isolated::Confirmation streamPrompt(nullptr);
  Isolated::StreamControls streamControls;
  Client c;
  Isolated::installViewer(c, streamPrompt, streamControls);
  if (smoke)
    c.setAutoDiscovery(false);
  if (commandLine.size() == 2 && commandLine.first() == "--test-artwork") {
    QFile cover(commandLine.last());
    if (!cover.open(QIODevice::ReadOnly)) return 5;
    auto thumb = Artwork::thumbnail(cover.read(8 * 1024 * 1024 + 1));
    return thumb.isNull() ? 5 : 0;
  }
  if (commandLine == QStringList{"--test-artwork"}) {
    QImage img(32, 48, QImage::Format_RGB32);
    img.fill(Qt::magenta);
    QByteArray bytes;
    QBuffer buf(&bytes);
    buf.open(QIODevice::WriteOnly);
    img.save(&buf, "PNG");
    auto thumb = Artwork::thumbnail(bytes);
    return !thumb.isNull() && thumb.pixelColor(3, 3) == QColor(Qt::magenta) &&
                   Artwork::thumbnail("<svg/>").isNull()
               ? 0
               : 5;
  }
  if (commandLine == QStringList{"--test-settings"}) {
    a.setApplicationName("Tsuki-test-" +
                         QString::number(a.applicationPid()));
    c.savePreference("192.0.2.1", "overlay", true);
    c.savePreference("192.0.2.1:47990", "grayscale", true);
    c.saveVrr("192.0.2.1", "1,500,9900,60,500,1");
    Client other;
    bool ok = other.vrr("192.0.2.1:47989") == "1,500,9900,60,500,1" &&
              other.vrr("192.0.2.1:47990") == "0,8ms,9950,120,500,1" &&
              other.preference("192.0.2.1:47989", "overlay") &&
              !other.preference("192.0.2.2", "overlay") &&
              !other.preference("192.0.2.1:47990", "overlay") &&
              other.preference("192.0.2.1:47990", "grayscale");
    QSettings().clear();
    return ok ? 0 : 3;
  }
  if (internalTest) return 2;
  if (commandLine == QStringList{"--test-discovery"}) {
    int n = 0;
    QObject::connect(&discovery, &Discovery::candidate, [&](QString ep) {
      ++n;
      qInfo().noquote() << "discovered" << ep;
    });
    QObject::connect(&discovery, &Discovery::finished,
                     [&] { a.exit(n ? 0 : 4); });
    discovery.scan();
    return a.exec();
  }
  const bool testEditor = commandLine == QStringList{"--test-plugin-settings"};
  if (testEditor || (commandLine.value(0) == "--plugin-settings" && commandLine.size() <= 2)) {
    QQmlEngine engine;
    PluginSettingsHost settings(engine, *c.plugins());
    if (testEditor) {
      // Exercise the packaged editor and companion even with no launcher RCC.
      QObject::connect(c.plugins(), &LauncherPlugins::changed, &engine, [&] {
        if (!c.plugins()->busy())
          a.exit(c.plugins()->ok() && a.launcher && a.launcher->property("hasForm").toBool() ? 0 : 6);
      }, Qt::QueuedConnection);
      QTimer::singleShot(15000, &engine, [&] { a.exit(6); });
    }
    a.launcher = settings.open(nullptr, commandLine.value(1));
    return a.launcher ? runLauncher(a, c) : 1;
  }
  auto args = commandLine;
  if (smoke)
    args.clear();
#if defined(Q_OS_LINUX) || defined(Q_OS_MACOS) || defined(TSUKI_ISOLATED_WINDOWS_LAUNCHER)
  if (args.value(0) == "--library-view") {
    if (!c.configureLibraryView(args.mid(1))) {
      qCritical("Usage: --library-view REVIEW RECEIPT [and REVIEW RECEIPT]... ENDPOINT HOST_ID_HEX APP_ID [APP_ID ...]");
      return 2;
    }
    args.clear();
  }
#endif
  bool builtIn = recoverySmoke || args == QStringList{"--bundled-launcher"};
  const bool isolatedLauncher = args == QStringList{"--isolated-launcher"};
  if (builtIn || isolatedLauncher) args.clear();
  const auto cli = CliRequest::parse(args);
  if (!cli.valid) {
    qCritical("Usage: %s [--plugin-settings [ID] | pair [IP[:PORT]|--search] | "
              "start IP[:PORT]|--search APP | quit IP[:PORT]|--search]",
              qPrintable(QFileInfo(a.applicationFilePath()).fileName()));
    return 2;
  }
  if (cli.properties.contains("serviceEndpoint") && (grant.isEmpty() || !c.configureService(cli.properties, grant))) {
    qCritical("Open Tsuki from Amaterasu with a compatible launch provider enabled.");
    return 2;
  }
#ifdef Q_OS_WIN
  // Installed packages only. Never launch a helper selected by a scene or
  // look for one next to an arbitrary portable UI directory.
  QSettings machine(R"(HKEY_LOCAL_MACHINE\SOFTWARE\Tsuki\Setup)", QSettings::Registry64Format);
  const auto installRoot = smoke || !portableData.isEmpty() ? QString{} : TsukiSetup::installedRoot(machine, QCoreApplication::applicationDirPath());
  const bool registeredGeneration = !smoke && portableData.isEmpty() &&
      TsukiSetup::installedGeneration(machine, QCoreApplication::applicationDirPath(),
                                      QDir::fromNativeSeparators(qEnvironmentVariable("LOCALAPPDATA")));
  QSettings setupPreferences(portableData.isEmpty()
                                 ? QStringLiteral("HKEY_CURRENT_USER\\Software\\Nonary\\Tsuki\\Installer")
                                 : portableData + "/setup.ini",
                             portableData.isEmpty() ? QSettings::NativeFormat : QSettings::IniFormat);
  const auto updater = QDir(installRoot).filePath("InstallerUpdates.exe");
  if (!installRoot.isEmpty() && args.isEmpty() && QFileInfo::exists(updater))
    QProcess::startDetached(updater, {"/watch", QString::number(QCoreApplication::applicationPid())}, installRoot);
#endif
#ifdef Q_OS_MACOS
  const auto uiDirectory = QDir(QCoreApplication::applicationDirPath() + "/../Resources/core-plugins");
#else
  const auto uiDirectory = QDir(QCoreApplication::applicationDirPath() + "/core-plugins");
#endif
  // The trusted display shell and a native, package-selected scene both
  // occupy qrc:/. Remove the former before registering a native replacement.
  if (!coreSandboxActive() && !builtIn) {
    Q_CLEANUP_RESOURCE(ui);
  }
  CoreUpdates coreUpdates(launcherBackendPath());
#if defined(Q_OS_WIN) || defined(Q_OS_LINUX)
  // The trusted companion owns scheduling and policy. An isolated scene
  // cannot provide a path, key, arguments, or a release URL.
  if (!smoke && !internalTest && !qEnvironmentVariableIsSet("STREAMING_MODULES")) {
    QObject::connect(&coreUpdates, &CoreUpdates::reportChanged, &a, [&] {
      const auto report = coreUpdates.report();
      const auto op = coreUpdates.operation();
      if (op != "tick" || report.value("mode") != "install") return;
      const auto channel = report.value("channel").toString();
      if (channel != "pre-release") return;
      const auto dir = QFileInfo(launcherBackendPath()).absoluteDir();
#ifdef Q_OS_WIN
      const auto fetch = dir.filePath("tsuki-update.exe");
#else
      const auto fetch = dir.filePath("tsuki-update");
#endif
      if (!QFileInfo::exists(fetch)) return;
      QProcess process;
      auto environment = QProcessEnvironment::systemEnvironment();
      environment.remove("STREAMING_LAUNCH_V1");
      process.setProcessEnvironment(environment);
      process.setProgram(fetch);
      process.setArguments({op, channel});
      process.setStandardInputFile(QProcess::nullDevice());
      process.startDetached();
    });
  }
#endif
  PluginUpdates pluginUpdates(launcherBackendPath(), [&] {
    auto *manager = c.plugins();
    if (manager->loaded() && !manager->busy()) manager->run("state");
  });
  const auto startUpdates = [&] {
    if (!smoke && !internalTest) pluginUpdates.start();
#ifdef Q_OS_WIN
    if (registeredGeneration || !installRoot.isEmpty() || !portableData.isEmpty())
      return TsukiSetup::start(coreUpdates, setupPreferences);
#endif
    coreUpdates.start();
  };
  QNetworkAccessManager releaseNetwork;
  const auto cpu = QSysInfo::buildCpuArchitecture();
  const auto arch = cpu == "x86_64" ? QStringLiteral("x64")
                    : cpu == "arm64" ? QStringLiteral("arm64")
                    : cpu == "i386"  ? QStringLiteral("x86")
                                     : QString{};
  LauncherUpdates updates(releaseNetwork, QStringLiteral(TSUKI_UPDATE_REPO),
                          QStringLiteral(TSUKI_VERSION), arch);
  QString settingsSection;
#if defined(Q_OS_LINUX) || defined(Q_OS_MACOS) || defined(TSUKI_ISOLATED_WINDOWS_LAUNCHER)
  if (coreSandboxActive() && args.isEmpty() && !builtIn) {
    const auto id = StreamingQt::launcherBindingId(uiDirectory);
    const bool stock = id == "core.launcher-ui";
    // Normal Tsuki actions originate in compiled QML, not a downloaded scene.
    // Keep the signed scene available by opt-in, with all broker prompts intact.
    QDir sceneDirectory = uiDirectory;
    QTemporaryDir snapshot;
    bool selected = false;
    if (stock && (isolatedLauncher || smoke) && snapshot.isValid()) {
      // A signed scene goes only to the offscreen sandbox. Linux snapshots
      // these bytes into a private mount. Windows reselects in the companion.
      QProcess verifier;
      const auto path = snapshot.filePath(id + ".rcc");
      verifier.setStandardOutputFile(path);
      verifier.start(launcherBackendPath(), {"plugins", "launcher-scene"});
      selected = verifier.waitForFinished(8000) && verifier.exitStatus() == QProcess::NormalExit &&
                 !verifier.exitCode() && QFileInfo(path).size() > 0;
#if defined(Q_OS_LINUX) || defined(Q_OS_MACOS)
      sceneDirectory = QDir(snapshot.path());
#endif
    }
    if (!id.isEmpty() && (!stock || selected)) {
      // Keep CLI/service grants, settings and the native window in this process.
      Isolated::SceneWindow window(c, discovery, smoke);
      if (window.open(sceneDirectory, id)) {
        if (smoke) return 0;
        a.setLauncherWindow(&window);
        c.setLauncherBinding(id);
        QQmlEngine editor;
        PluginSettingsHost settings(editor, *c.plugins());
        Isolated::LauncherTools tools(editor, window, c, updates);
        const auto openTools = [&] {
          if (window.failed()) return;
          if (auto *panel = tools.open()) a.settings = panel;
        };
        QShortcut localTools(QKeySequence(Qt::Key_F9), &window);
        localTools.setAutoRepeat(false);
        QObject::connect(&localTools, &QShortcut::activated, &window, openTools);
        QObject::connect(c.plugins(), &LauncherPlugins::settingsRequested, &editor,
                         [&](const QString &id) {
                           if (window.isVisible() && !window.failed() && !window.sessionOwnsInput() &&
                               !tools.visible())
                             a.settings = settings.open(&window, id);
                         }, Qt::QueuedConnection);
        QShortcut shortcut(QKeySequence("Ctrl+Shift+P"), &window);
        QObject::connect(&shortcut, &QShortcut::activated, &window, [&] {
          a.settings = settings.open(&window, {});
        });
        bool recover = false;
        QShortcut recovery(QKeySequence(Qt::Key_F10), &window);
        QObject::connect(&recovery, &QShortcut::activated, &window, [&] {
          if (window.sessionOwnsInput()) return;
          recover = true;
          a.exit(0);
        });
        QObject::connect(&window, &Isolated::SceneWindow::builtInRequested, &window, [&](bool plugins) {
          if (window.sessionOwnsInput() || window.failed() || !window.isVisible()) return;
          settingsSection = plugins ? "plugins" : "updates";
          recover = true;
          a.exit(0);
        });
        QObject::connect(&updates, &LauncherUpdates::changed, &window, [&, title = window.title()] {
          window.setTitle(updates.state() == LauncherUpdates::Available ?
              QObject::tr("Tsuki %1 available · F9 for updates").arg(updates.pendingVersion()) : title);
        });
        window.present();
        updates.start();
        startUpdates();
        const int result = runLauncher(a, c, launcherBackendPath(), smoke, openTools);
        c.setLauncherBinding({});
        if (!recover && !window.failed()) return result;
      }
      // Recovery uses the compiled scene and its own navigation defaults.
      // A broken layout or input update must never block a rollback.
      if (smoke) return 1;
      builtIn = true;
    }
  }
#endif
  StreamingQt::LauncherUi ui;
  if (builtIn) {
    ui = {QUrl(QStringLiteral("qrc:/Main.qml")), QStringLiteral("core.launcher-ui"), {}};
  } else if (coreSandboxActive() && !args.isEmpty() &&
             !StreamingQt::launcherBindingId(uiDirectory).isEmpty()) {
    ui = StreamingQt::loadCompiledLauncherUi(launcherBackendPath());
  } else {
    ui = StreamingQt::loadLauncherUi(uiDirectory, launcherBackendPath(), coreSandboxActive());
  }
  if (ui.scene.isEmpty()) {
    qCritical().noquote() << "Missing or incompatible launcher-ui/1 provider in" << uiDirectory.path();
    if (smoke || !args.isEmpty()) return 1;
    // Keep the opt-out reachable even on a system without isolation support.
    // No launcher resources or plugin-selected code run in the recovery view.
    QQmlApplicationEngine recovery;
    LauncherPreferences preferences(recovery, {}, LauncherDefaults::load());
    recovery.setInitialProperties({{"launcherPreferences", QVariant::fromValue(&preferences)}});
    recovery.load(QUrl(QStringLiteral("qrc:/streaming-settings/LauncherRecovery.qml")));
    return recovery.rootObjects().isEmpty() ? 1 : a.exec();
  }
  Artwork artwork(launcherBackendPath());
  if (cli.properties.contains("serviceEndpoint"))
    artwork.configureService(cli.properties.value("serviceEndpoint").toString(), grant);
  // Bind before creating QML so Component.onCompleted can submit a request.
  // Enqueued calls run only after the root and its trusted prompt are ready.
  Isolated::Confirmation confirmation(nullptr);
  LauncherBroker actions(c, confirmation, [&c](const QJsonObject &reply) { c.actions()->receive(reply); },
                         [&] { return !smoke && a.launcher && !c.launchContext().hosted; });
  c.actions()->setTransport([broker = QPointer<LauncherBroker>(&actions)](const QJsonObject &request) {
    if (broker) broker->handle(request);
  });
  QQmlApplicationEngine e;
  e.rootContext()->setContextProperty("coreUpdater", &coreUpdates);
#ifdef Q_OS_WIN
  e.rootContext()->setContextProperty("installedTsuki", !installRoot.isEmpty());
#endif
  e.rootContext()->setContextProperty("artwork", &artwork);
  e.rootContext()->setContextProperty("discovery", &discovery);
  e.rootContext()->setContextProperty("backend", &c);
  // An empty owner keeps smoke tests independent of the user's plugin store.
  const auto defaults = LauncherDefaults::load();
  c.setLauncherDefaults(defaults);
  auto *preferences = new LauncherPreferences(e, smoke ? QString{} : ui.id, defaults);
  preferences->setParent(&e);
  QObject::connect(preferences, &LauncherPreferences::automaticPluginUpdatesChanged,
                   &pluginUpdates, &PluginUpdates::check);
  QVariantMap initial{{"launcherPreferences", QVariant::fromValue(preferences)},
                      {"launcherUpdates", QVariant::fromValue(&updates)},
                      {"cliRequest", cli.properties}};
  if (!ui.layout.isEmpty()) initial.insert("launcherLayout", ui.layout);
  e.setInitialProperties(initial);
  QObject::connect(&e, &QQmlEngine::exit, &a, [&a](int code) { a.exit(code); },
                   Qt::QueuedConnection);
  PluginSettingsHost settings(e, *c.plugins());
  QObject::connect(c.plugins(), &LauncherPlugins::settingsRequested, &e,
                   [&](const QString &id) { a.settings = settings.open(a.launcher, id); },
                   Qt::QueuedConnection);
  e.load(ui.scene);
  if (e.rootObjects().isEmpty())
    return 1;
  a.setLauncherWindow(qobject_cast<QWindow *>(e.rootObjects().first()));
  if (!a.launcher) {
    qCritical("The launcher-ui/1 root must be a Window");
    return 1;
  }
  confirmation.setTransientParent(a.launcher);
  auto *shortcut = new QShortcut(QKeySequence("Ctrl+Shift+P"), a.launcher);
  QObject::connect(shortcut, &QShortcut::activated, &c, [&] { c.plugins()->showSettings(); });
  if (smoke)
    QTimer::singleShot(500, &a, [&] {
      QVariant result;
      bool ran =
          QMetaObject::invokeMethod(e.rootObjects().first(), "smokeShelf",
                                    Q_RETURN_ARG(QVariant, result));
      a.exit(ran && result.toBool() ? 0 : 2);
    });
  if (!smoke) {
    startUpdates();
    updates.start();
    if (!settingsSection.isEmpty())
      QMetaObject::invokeMethod(a.launcher, "openBuiltInSettings", Qt::QueuedConnection,
                                Q_ARG(QVariant, QVariant(settingsSection)));
  }
  return runLauncher(a, c, builtIn ? QString{} : launcherBackendPath(), smoke);
}
