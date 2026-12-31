// Run with QT_QPA_PLATFORM=offscreen. All companion activity stays in a
// disposable profile and talks to this fixture, never to a real host.
#include "../isolated/hostbridge.h"
#include "../isolated/display.h"
#include "test_isolated_workerbridge.h"
#include "bridge_companion.h"
#include <QTemporaryDir>
#include <QtTest>
#include <memory>

class IsolatedBridgeTest : public QObject {
  Q_OBJECT
  QTemporaryDir root;
  QString path;
  const QString ep = "192.0.2.4";
  QList<QJsonObject> replies;
  QWindow *confirmation() {
    auto *win = QGuiApplication::focusWindow();
    return win && win->isVisible() && win->objectName() == "isolatedLauncherConfirmation" ? win : nullptr;
  }
  void allow() {
    QTRY_VERIFY(confirmation());
    QTest::keyClick(confirmation(), Qt::Key_Right);
    QTest::keyClick(confirmation(), Qt::Key_Return);
  }
  QJsonObject run(QString cmd, QStringList args = {}) const {
    return {{"op", "run"}, {"ep", ep}, {"cmd", cmd}, {"args", QJsonArray::fromStringList(args)}};
  }
  QJsonObject last(const QString &op) const {
    for (auto it = replies.crbegin(); it != replies.crend(); ++it)
      if (it->value("op") == op) return *it;
    return {};
  }

private slots:
  void initTestCase() {
    QVERIFY(root.isValid());
    QCoreApplication::setOrganizationName("TsukiTest");
    QCoreApplication::setApplicationName("isolated-bridge");
    QSettings::setDefaultFormat(QSettings::IniFormat);
    QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, root.path());
    QSettings::setPath(QSettings::IniFormat, QSettings::SystemScope, root.path());
    QVERIFY(qputenv("TSUKI_BRIDGE_FIXTURE", root.path().toUtf8()));
    const QSettings settings;
    QCOMPARE(settings.format(), QSettings::IniFormat);
    QVERIFY(settings.fileName().startsWith(root.path() + '/'));
    for (auto kind : {QStandardPaths::AppLocalDataLocation, QStandardPaths::CacheLocation,
                      QStandardPaths::DesktopLocation, QStandardPaths::GenericDataLocation})
      QVERIFY(QStandardPaths::writableLocation(kind).startsWith(root.path() + '/'));
#ifdef Q_OS_WIN
    // Staged companion copies need the same private Qt DLLs as this test.
    const auto dlls = QDir::toNativeSeparators(QCoreApplication::applicationDirPath()).toLocal8Bit();
    QVERIFY(qputenv("PATH", dlls + ';' + qgetenv("PATH")));
#endif
    path = BridgeFixture::install(root.path());
    QVERIFY(!path.isEmpty());
  }
  void init() {
    replies.clear();
    QSettings().clear(); // private temporary INI profile set in initTestCase
  }
  void workerBridge() { QVERIFY(testIsolatedWorkerBridge()); }
  void builtInSettingsHandoff() {
    QWindow window;
    Client c(path);
    StreamingQt::Discovery d(path);
    Isolated::HostBridge host(c, d, &window, [](const auto &) {}, false, path);
    Isolated::WorkerPlugins scene([&](const auto &m) { host.handle(m); });
    QList<bool> requests;
    host.openBuiltIn = [&](bool plugins) { requests.append(plugins); };
    window.show();
    window.requestActivate();
    QTRY_VERIFY(window.isActive());
    host.handle({{"op", "builtInSettings/1"}, {"plugins", true}, {"action", "install"}});
    host.handle({{"op", "builtInSettings/1"}, {"plugins", "yes"}});
    QVERIFY(!confirmation());
    scene.openBuiltIn(true);
    QCOMPARE(requests, QList<bool>{true});
    host.revoke();
    scene.openBuiltIn(false);
    QVERIFY(!confirmation());
  }
  void pluginEditorHandoff() {
    QWindow window;
    Client c(path);
    StreamingQt::Discovery d(path);
    Isolated::HostBridge host(c, d, &window, [this](const auto &m) { replies << m; }, false, path);
    Isolated::WorkerBridge scene([&](const QJsonObject &m) { host.handle(m); });
    QSignalSpy opened(c.plugins(), &StreamingQt::LauncherPlugins::settingsRequested);
    window.show();
    window.requestActivate();
    QTRY_VERIFY(window.isActive());
    auto *manager = qobject_cast<Isolated::WorkerPlugins *>(scene.plugins());
    QVERIFY(manager);
    manager->showSettings("core.unknown");
    host.handle({{"op", "showSettings/1"}, {"page", ""}, {"overrides", QJsonObject{}}});
    QVERIFY(!confirmation());
    manager->showSettings();
    QCOMPARE(opened.size(), 1);
    QCOMPARE(opened.first().first().toString(), QString());
    host.revoke();
    manager->showSettings();
    QVERIFY(!confirmation());
    QCOMPARE(opened.size(), 1);
  }
  void validatedPcStatus() {
    QWindow window;
    Client c(path);
    c.rememberPc(ep, "Sample");
    StreamingQt::Discovery d(path);
    Isolated::HostBridge host(c, d, &window, [this](const auto &m) { replies << m; }, false, path);
    window.show();
    window.requestActivate();
    QTRY_VERIFY(window.isActive());
    auto wrong = run("probe");
    wrong["ep"] = "192.0.2.42";
    host.handle(wrong);
    host.handle(run("probe", {"extra"}));
    QCOMPARE(last("done")["ok"], false);
    QVERIFY(!confirmation());
    replies.clear();
    host.handle(run("probe"));
    QVERIFY(!confirmation());
    QTRY_COMPARE(last("done")["ok"], true);
    QCOMPARE(last("message")["text"], "Unverified PC response. Game running. Reports paired.");
    for (const auto &reply : std::as_const(replies)) {
      const auto data = QJsonDocument(reply).toJson();
      QVERIFY(!data.contains("private") && !data.contains("secret") && !data.contains("47984"));
    }
    host.handle(run("probe")); // rate limited
    QCOMPARE(last("done")["ok"], false);
    QVERIFY(!confirmation());
  }
  void rapidReactivationPreservesPairedStatus() {
    QWindow window;
    Client c(path);
    c.rememberPc(ep, "Sample");
    StreamingQt::Discovery d(path);
    Isolated::HostBridge host(c, d, &window, [this](const auto &m) { replies << m; }, false, path);
    const QJsonObject poll{{"op", "check"}, {"ep", ep}};
    host.handle(poll);
    QTRY_COMPARE(last("availability")["state"], "paired");
    replies.clear();
    host.handle(poll);
    QTRY_COMPARE(last("availability")["state"], "paired");
    QCOMPARE(last("availability")["identity"], "61");
    replies.clear();
    host.handle(poll);
    host.revoke();
    QTest::qWait(300);
    QVERIFY(last("availability").isEmpty());
  }
  void providerHandlesHaveTheSameLimitsInBothModes() {
    const QDir package(root.filePath("provider"));
    const auto core = package.filePath("core-plugins");
    QVERIFY(QDir().mkpath(core));
    for (auto file : {"host-provider.json", "session-provider.json"}) {
      QFile binding(QDir(core).filePath(file));
      QVERIFY(binding.open(QFile::WriteOnly));
      binding.write("{}");
    }
    const QString endpoint(512, 'a'), game(512, 'b');
    const auto helper = BridgeFixture::install(package.path(), "mock-provider");
    QVERIFY(!helper.isEmpty());
    Client c(helper);
    QVERIFY(c.validEndpoint(endpoint));
    QVERIFY(!c.validEndpoint(endpoint + "z"));
    c.rememberPc(endpoint, "Sample");
    StreamingQt::Discovery d(helper);
    QWindow window;
    Isolated::HostBridge host(c, d, &window, [this](const auto &m) { replies << m; }, false, helper);
    window.show();
    window.requestActivate();
    QTRY_VERIFY(window.isActive());
    auto library = run("ui-library-v3");
    library["ep"] = endpoint;
    host.handle(library);
    QVERIFY(!confirmation());
    QTRY_COMPARE(last("done")["ok"], true);
    QVERIFY(c.currentGame(endpoint, game));
    window.requestActivate();
    QTRY_VERIFY(window.isActive());
    auto launch = run("stream", {game + "x", "--launch"});
    launch["ep"] = endpoint;
    host.handle(launch);
    QCOMPARE(last("done")["ok"], false);
    QVERIFY(!confirmation());
    launch["args"] = QJsonArray{game, "--launch"};
    host.handle(launch);
    QVERIFY(!confirmation());
    QTRY_COMPARE(last("done")["ok"], true);
    QFile played(helper + ".played");
    QVERIFY(played.open(QFile::ReadOnly));
    QCOMPARE(played.readAll(), (endpoint + '\n' + game + '\n').toUtf8());
  }
  void sceneSettingsStayWithTheirOwner() {
    const QString owner = "core.launcher-ui.example";
    const QString other = "core.video-filter.example";
    const auto helper = BridgeFixture::install(root.path(), "mock-settings");
    QVERIFY(!helper.isEmpty());
    auto inventory = [&](QChar ch) {
      QJsonArray providers, pages;
      for (const auto &id : {owner, other}) {
        QJsonObject row{{"id", id}, {"name", "Fixture"}, {"packaged", true},
                        {"contract", id == owner ? "launcher-ui/1" : "video-filter/1"}};
        providers.append(row);
        row["revision"] = QString(64, id == owner ? ch : QChar('e'));
        row["settings"] = QJsonArray{QJsonObject{{"key", "compact"}, {"kind", "boolean"},
          {"label", "Compact"}, {"help", ""}, {"choices", QJsonArray{}}, {"default", false}}};
        row["invalid"] = false;
        row["config"] = QJsonObject{{"compact", false}};
        row["overridden"] = QJsonArray{};
        pages.append(row);
      }
      const QJsonObject catalog{{"contract", "plugin-settings/1"}, {"pages", pages}};
      const QJsonObject state{{"settings", catalog}, {"providers", providers}, {"repositories", QJsonArray{}},
                              {"installed", QJsonArray{}}, {"available", QJsonArray{}}};
      QVERIFY(StreamingQt::PluginWire::state(state));
      QFile file(helper + ".inventory");
      QVERIFY(file.open(QFile::WriteOnly | QFile::Truncate));
      const auto data = QJsonDocument(QJsonObject{
        {"ok", true}, {"state", state}, {"code", "ok"}, {"message", ""}}).toJson(QJsonDocument::Compact);
      QCOMPARE(file.write(data + '\n'), data.size() + 1);
    };
    inventory('a');
    Client c(helper);
    StreamingQt::Discovery d(helper);
    QWindow window;
    Isolated::HostBridge host(c, d, &window, [this](const auto &m) { replies << m; }, false, helper);
    host.bindSceneSettings(owner);
    host.bindSceneSettings("core.launcher-ui.someone-else"); // cannot rebind
    window.show();
    window.requestActivate();
    QTRY_VERIFY(window.isActive());
    QTRY_VERIFY(c.plugins()->loaded());
    const auto exposed = last("plugins")["settingsPages"].toArray();
    QCOMPARE(exposed.size(), 2);
    QCOMPARE(exposed[0].toObject()["revision"], QString(64, 'a'));
    QVERIFY(!exposed[1].toObject().contains("revision"));
    auto edit = [](int seq, QChar ch) {
      return QJsonObject{{"op", "sceneSettings/1"}, {"seq", seq}, {"revision", QString(64, ch)},
                         {"overrides", QJsonObject{{"compact", true}}}};
    };
    auto forged = edit(1, 'a');
    forged["id"] = other;
    host.handle(forged);
    host.handle(edit(2, 'e'));
    auto invalid = edit(3, 'a');
    invalid["overrides"] = QJsonObject{{"compact", 1}};
    host.handle(invalid);
    QCOMPARE(last("sceneSettings.reply/1")["seq"], 3);
    QCOMPARE(last("sceneSettings.reply/1")["ok"], false);
    QVERIFY(!confirmation());
    inventory('b');
    c.plugins()->run("state");
    QTRY_VERIFY(!c.plugins()->busy());
    host.handle(edit(4, 'a'));
    QCOMPARE(last("sceneSettings.reply/1")["seq"], 4);
    QCOMPARE(last("sceneSettings.reply/1")["ok"], false);
    window.requestActivate();
    QTRY_VERIFY(window.isActive());
    QTest::qWait(520);
    host.revoke();
    host.handle(edit(5, 'b'));
    QVERIFY(!confirmation());
    QVERIFY(!QFileInfo::exists(helper + ".write"));
  }
  void displayPreferencesArePrivate() {
    const auto hostKeys = QSettings().allKeys();
    Isolated::DisplaySettings first;
    first.load("core.launcher-ui.first");
    first.update({{"size", 120}, {"reducedMotion", true}, {"language", "en"},
                  {"displayMode", "maximized"}, {"controllerFullscreen", false},
                  {"sandboxCorePlugins", false}, {"pluginGuestAdmin", true},
                  {"settingsPath", "../launcher/v1"}, {"pairingPin", "secret"}});
    first.flush();
    Isolated::DisplaySettings same, second, invalid;
    same.load("core.launcher-ui.first");
    second.load("core.launcher-ui.second");
    invalid.load("core.launcher-ui.first/../launcher");
    invalid.update({{"size", 80}});
    invalid.flush();
    const QJsonObject expected{{"size",120}, {"reducedMotion",true}, {"language","en"},
                               {"displayMode","maximized"}, {"controllerFullscreen",false}};
    QCOMPARE(same.values(), expected);
    QVERIFY(second.values().isEmpty());
    QVERIFY(invalid.values().isEmpty());
    second.update({{"size", 10000}, {"language","../path"}, {"reducedMotion", "yes"},
                   {"displayMode","/bin/sh"}, {"controllerFullscreen", 1}});
    second.flush();
    QVERIFY(second.values().isEmpty());
    QCOMPARE(QSettings().allKeys().size(), hostKeys.size() + 1);
    QVERIFY(!QSettings().contains("launcher/v1/sandboxCorePlugins"));
    same.load("core.launcher-ui");
    QVERIFY(same.values().isEmpty());
    same.update({{"displayMode", "windowed"}});
    same.load("core.launcher-ui...bad");
    same.update({{"displayMode", "fullscreen"}});
    same.flush();
    QVERIFY(same.values().isEmpty());
    same.load("core.launcher-ui");
    QCOMPARE(same.values().value("displayMode").toString(), "windowed");
  }
  void options() {
    QVERIFY(Isolated::playbackOptions({"--mode=1920x1080x60", "--desktop=0,1,0,2,1", "--pad=0,1,0,1",
                                       "--profile=hevc10-444-hdr", "--vrr=1,8ms,9950,120,500,1",
                                       "--decoder=hardware", "--presentation=borderless,1,0",
                                       "--bitrate=20000", "--channels=2", "--stats"},
                                      false));
    for (auto s : {"--trace-dir=/tmp", "--launcher-pipe", "--desktop=1,0,0,7,1", "--profile=av1\n",
                   "--vrr=,", "--invocation=ff", "--launch", "--library-host=x", "--managed-plugins"})
      QVERIFY(!Isolated::playbackOptions({s}, false));
    QVERIFY(!Isolated::playbackOptions({"--desktop=0,0,0,0,1"}, true));
    QVERIFY(!Isolated::playbackOptions({"--stats", "--stats"}, false));
  }
  void noDataInSmokeMode() {
    QWindow window;
    Client c(path);
    c.rememberPc(ep, "Test");
    StreamingQt::Discovery d(path);
    Isolated::HostBridge host(
        c, d, &window, [this](const QJsonObject &msg) { replies << msg; }, true, path);
    auto init = host.initial();
    QVERIFY(init["savedPcs"].toObject().isEmpty());
    QVERIFY(init["profiles"].toObject().isEmpty());
    host.handle({{"op", "scan"}});
    host.handle({{"op", "check"}, {"ep", ep}});
    host.handle(run("ui-library-v3"));
    QCOMPARE(last("finished").value("op"), "finished");
    QCOMPARE(last("availability").value("state"), "unavailable");
    QCOMPARE(last("done").value("ok"), false);
  }
  void pairingPinStaysOnHost() {
    QWindow window;
    Client c(path);
    c.rememberPc(ep, "Test");
    StreamingQt::Discovery d(path);
    Isolated::HostBridge host(
        c, d, &window, [this](const QJsonObject &msg) { replies << msg; }, false, path);
    window.show();
    window.requestActivate();
    QTRY_VERIFY(window.isActive());
    host.handle(run("pair"));
    QVERIFY(!confirmation());
    QTRY_VERIFY(confirmation());
    for (const auto &reply : replies) QVERIFY(!QJsonDocument(reply).toJson().contains("1234"));
    QTest::keyClick(confirmation(), Qt::Key_Escape);
    QTRY_COMPARE(last("done").value("ok"), false);
  }
  void controllerChanges_data() {
    QTest::addColumn<bool>("isolated");
    QTest::newRow("linked") << false;
    QTest::newRow("worker bridge") << true;
  }
  void controllerChanges() {
    QFETCH(bool, isolated);
    QWindow window;
    Client c(path);
    StreamingQt::Discovery d(path);
    Isolated::Confirmation localPrompt(&window);
    std::unique_ptr<LauncherBroker> linked;
    std::unique_ptr<Isolated::HostBridge> host;
    Isolated::WorkerBridge scene([&](const auto &m) { host->handle(m); });
    auto *api = isolated ? scene.actions() : c.actions();
    const auto receive = [&](const QJsonObject &m) {
      replies << m;
      if (isolated) scene.receive(m);
      else api->receive(m);
    };
    if (isolated) {
      host = std::make_unique<Isolated::HostBridge>(c, d, &window, receive, false, path);
    } else {
      linked = std::make_unique<LauncherBroker>(c, localPrompt, receive, [] { return true; });
      api->setTransport([&](const auto &m) { linked->handle(m); });
    }
    QSignalSpy completed(api, &StreamingQt::LauncherActions::finished);
    QSignalSpy invalidated(api, &StreamingQt::LauncherActions::controllersChanged);
    window.show();
    window.requestActivate();
    QTRY_VERIFY(window.isActive());
    QVERIFY(c.metaObject()->indexOfMethod("controllerTopologyChanged()") < 0);
    QVERIFY(c.metaObject()->indexOfProperty("controllerGeneration") < 0);
    c.controllerTopologyChanged(); // no list, no notification
    QVERIFY(api->requestControllers());
    QVERIFY(!confirmation());
    QTRY_COMPARE(completed.size(), 1);
    QVERIFY(invalidated.isEmpty());
    const auto reply = completed.takeFirst();
    QVERIFY(reply[1].toBool());
    const auto snapshot = reply[2].toMap()["controllers"].toList();
    QCOMPARE(snapshot.size(), 2);
    QVariantList rows;
    for (const auto &row : snapshot)
      rows << QVariantMap{{"id", row.toMap()["id"]}, {"visible", true}, {"telemetry", false}};
    window.requestActivate();
    QTRY_VERIFY(window.isActive());
    auto sharing = rows.last().toMap();
    sharing["telemetry"] = true;
    rows.last() = sharing;
    QVERIFY(api->saveControllers(rows));
    QTRY_VERIFY(confirmation());
    auto *review = confirmation();
    c.controllerTopologyChanged();
    c.controllerTopologyChanged();
    QTest::qWait(80);
    QCOMPARE(confirmation(), review);
    QVERIFY(completed.isEmpty());
    QVERIFY(invalidated.isEmpty());
    allow(); // the stale save cannot reach the companion
    QTRY_COMPARE(completed.size(), 1);
    QVERIFY(!completed.takeFirst()[1].toBool());
    QTRY_COMPARE(invalidated.size(), 1);
    QCOMPARE(last("launcher.controllersChanged/1").size(), 1);
    QVERIFY(!QFileInfo::exists(path + ".controllers"));
    QVERIFY(api->saveControllers(rows));
    QTRY_COMPARE(completed.size(), 1);
    QVERIFY(!completed.takeFirst()[1].toBool());
    QVERIFY(!confirmation());
    c.controllerTopologyChanged(); // still no fresh list
    window.requestActivate();
    QTRY_VERIFY(window.isActive());
    QVERIFY(api->requestControllers());
    QVERIFY(!confirmation());
    QTRY_COMPARE(completed.size(), 1);
    const auto refreshed = completed.takeFirst();
    QVERIFY(refreshed[1].toBool());
    const auto freshRows = refreshed[2].toMap()["controllers"].toList();
    QCOMPARE(freshRows.size(), 2);
    QVERIFY(freshRows.first().toMap()["id"] != snapshot.first().toMap()["id"]);
    c.controllerTopologyChanged();
    if (host) host->revoke();
    else linked->revoke();
    QTest::qWait(80);
    QCOMPARE(invalidated.size(), 1);
  }
  void controllerEditsAreBoundToOneActivation() {
    QWindow window;
    Client c(path);
    StreamingQt::Discovery d(path);
    Isolated::HostBridge host(c, d, &window, [this](const auto &m) { replies << m; }, false, path);
    window.show();
    window.requestActivate();
    QTRY_VERIFY(window.isActive());
    int seq = 0;
    auto action = [&](QString method, QJsonObject body = {}) {
      host.handle({{"op", "launcher.action/1"}, {"seq", ++seq}, {"action", method}, {"body", body}});
    };
    const auto reply = [&] { return last("launcher.reply/1"); };
    action("controllers", {{"caller", "privileged"}});
    QCOMPARE(reply()["ok"], false);
    action("controllers");
    QVERIFY(!confirmation());
    QTRY_COMPARE(reply()["seq"].toInt(), seq);
    QVERIFY(reply()["ok"].toBool());
    const auto rows = reply()["value"].toObject()["controllers"].toArray();
    QCOMPARE(rows.size(), 2);
    auto first = rows[0].toObject(), second = rows[1].toObject();
    QVERIFY(first["id"] != second["id"]);
    QCOMPARE(first["family"], second["family"]);
    QVERIFY(!QJsonDocument(rows).toJson().contains("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"));
    QVERIFY(!QJsonDocument(reply()).toJson().contains("core.fixture"));
    const auto edit = [](QJsonObject row, bool visible, bool telemetry) {
      return QJsonObject{{"id", row["id"]}, {"visible", visible}, {"telemetry", telemetry}};
    };
    const auto a = edit(first, false, false), b = edit(second, true, true);
    for (const auto &bad : {QJsonArray{a}, QJsonArray{a, a},
                            QJsonArray{edit(first, true, true), b},
                            QJsonArray{a, edit(second, false, true)},
                            QJsonArray{a, QJsonObject{{"id", "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"},
                                                      {"visible", true}, {"telemetry", true}}}}) {
      action("saveControllers", {{"controllers", bad}});
      QCOMPARE(reply()["ok"], false);
      QVERIFY(!confirmation());
    }
    window.requestActivate();
    QTRY_VERIFY(window.isActive());
    const QJsonObject valid{{"controllers", QJsonArray{b, a}}};
    action("saveControllers", valid);
    QTRY_VERIFY(confirmation());
    QVERIFY(!QFileInfo::exists(path + ".controllers"));
    allow();
    QTRY_COMPARE(reply()["seq"].toInt(), seq);
    QVERIFY(reply()["ok"].toBool());
    const auto saved = reply()["value"].toObject()["controllers"].toArray();
    QCOMPARE(saved[0].toObject()["visible"], true);
    QCOMPARE(saved[0].toObject()["telemetry"], true);
    QCOMPARE(saved[1].toObject()["visible"], false);
    QVERIFY(saved[0].toObject()["id"] != b["id"]);
    QFile written(path + ".controllers");
    QVERIFY(written.open(QIODevice::ReadOnly));
    const auto payload = QJsonDocument::fromJson(written.readAll()).object()["controllers"].toArray();
    QCOMPARE(payload[0].toObject()["id"], "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb");
    QCOMPARE(payload[1].toObject()["id"], "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa");
    QCOMPARE(payload[1].toObject()["visible"], false);
    action("saveControllers", valid); // previous generation
    QCOMPARE(reply()["ok"], false);
    Isolated::HostBridge peer(c, d, &window, [this](const auto &m) { replies << m; }, false, path);
    peer.handle({{"op", "launcher.action/1"}, {"seq", 1}, {"action", "saveControllers"},
                 {"body", QJsonObject{{"controllers", QJsonArray{
                     edit(saved[0].toObject(), true, false), edit(saved[1].toObject(), true, false)}}}}});
    QCOMPARE(reply()["ok"], false);
    QVERIFY(!confirmation());
  }

  void wakeAvailability() {
    QList<QJsonObject> requests;
    Isolated::WorkerBridge scene([&](const auto &m) { requests << m; });
    auto refresh = [&](QJsonValue flag) {
      const QJsonObject row{{"mac", "02:12:34:56:78:9a"}, {"id", "private"}, {"canWake", flag}};
      scene.receive({{"op", "init"}, {"savedPcs", QJsonObject{{ep, "PC"}}},
                     {"info", QJsonObject{{ep, row}, {"192.0.2.199", row}}}});
    };
    refresh(true);
    const auto view = scene.lastInfo(ep);
    QCOMPARE(view.size(), 2);
    QCOMPARE(view.value("mac").metaType().id(), int(QMetaType::Bool));
    QVERIFY(view.value("mac").toBool() && view.value("canWake").toBool());
    QVERIFY(scene.lastInfo("192.0.2.199").isEmpty());
    for (auto value : QJsonArray{false, "true", 1, QJsonValue::Null}) {
      refresh(value);
      QVERIFY(!scene.lastInfo(ep).contains("mac"));
      QVERIFY(!scene.wakePc(ep));
    }
    refresh(true);
    scene.receive({{"op", "init"}});
    QVERIFY(scene.lastInfo(ep).isEmpty());
    QVERIFY(!scene.wakePc(ep));
    QVERIFY(requests.isEmpty());
  }

  void knownPcOnly() {
    QWindow window;
    Client c(path);
    c.rememberPc(ep, "PC");
    const auto key = "pcInfo/" + ep;
    QSettings().setValue(key, QVariantMap{{"mac", "02:12:34:56:78:9a"}});
    StreamingQt::Discovery d(path);
    Isolated::WorkerBridge *sceneWorker = nullptr;
    Isolated::HostBridge host(c, d, &window, [this, &sceneWorker](const auto &m) {
      replies << m;
      if (sceneWorker) sceneWorker->receive(m);
    }, false, path);
    Isolated::WorkerBridge scene([&](const auto &m) { host.handle(m); });
    sceneWorker = &scene;
    QSignalSpy legacy(&scene, &Isolated::WorkerBridge::message);
    QSignalSpy structured(&scene, &Isolated::WorkerBridge::connectivityResult);
    const auto init = host.initial();
    QCOMPARE(init["info"].toObject()[ep].toObject()["canWake"], true);
    QVERIFY(!init["info"].toObject()[ep].toObject().contains("mac"));
    QVERIFY(!QJsonDocument(init).toJson().contains("02:12:34:56:78:9a"));
    window.show();
    window.requestActivate();
    QTRY_VERIFY(window.isActive());
    for (const auto &bad : {run("test-network", {"192.0.2.8"}), run("test-network", {"--unsafe"})}) {
      host.handle(bad);
      QCOMPARE(last("done")["ok"], false);
    }
    auto invalid = run("test-network");
    invalid["caller"] = "core.launcher-ui.fake";
    host.handle(invalid);
    QVERIFY(!confirmation());
    invalid.remove("caller");
    invalid["ep"] = "192.0.2.199";
    host.handle(invalid);
    QCOMPARE(last("done")["ok"], false);
    int seq = 0;
    auto wake = [&](const QJsonObject &body) {
      host.handle({{"op", "launcher.action/1"}, {"seq", ++seq}, {"action", "wake"}, {"body", body}});
    };
    wake({{"ep", "192.0.2.199"}});
    QCOMPARE(last("launcher.reply/1")["ok"], false);
    wake({{"ep", ep}, {"mac", "02:12:34:56:78:9a"}});
    QCOMPARE(last("launcher.reply/1")["ok"], false);
    QVERIFY(!confirmation());
    wake({{"ep", ep}});
    QTRY_VERIFY(confirmation());
    QSettings().setValue(key, QVariantMap{{"mac", "02:12:34:56:78:99"}});
    allow(); // already stale
    QCOMPARE(last("launcher.reply/1")["ok"], false);
    window.requestActivate();
    QTRY_VERIFY(window.isActive());
    legacy.clear();
    structured.clear();
    replies.clear();
    host.handle(run("test-network"));
    QTRY_VERIFY(confirmation());
    QVERIFY(!QFileInfo::exists(path + ".test"));
    allow();
    QTRY_COMPARE(last("done")["ok"], true);
    const auto connectivity = last("connectivityResult/1")["result"].toObject();
    QCOMPARE(connectivity["status"].toString(), "inconclusive");
    QVERIFY(connectivity["blocked"].toArray().isEmpty());
    QTRY_COMPARE(structured.size(), 1);
    QCOMPARE(structured.first().first().toMap()["status"].toString(), "inconclusive");
    QTRY_COMPARE(legacy.size(), 1);
    QCOMPARE(legacy.first().first().toString(), "Test infrastructure unreachable; the result is inconclusive.");
    for (const auto &reply : replies) QVERIFY(!QJsonDocument(reply).toJson().contains("private diagnostic"));
    QFile executed(path + ".test");
    QVERIFY(executed.open(QIODevice::ReadOnly));
    QCOMPARE(executed.readAll(), QByteArray("test-network 192.0.2.4\n"));
    host.handle(run("test-network")); // rate limit
    QCOMPARE(last("done")["ok"], false);
  }

  void settingsAndGameScope() {
    QWindow window;
    Client c(path);
    c.rememberPc(ep, "PC");
    c.saveVideo(ep, {{"kbps", 18000}, {"tracing", true}});
    StreamingQt::Discovery d(path);
    Isolated::WorkerBridge *worker = nullptr;
    Isolated::HostBridge host(c, d, &window, [&](const QJsonObject &msg) {
      replies << msg;
      if (worker) worker->receive(msg);
    }, false, path);
    Isolated::WorkerBridge scene([&](const QJsonObject &msg) { host.handle(msg); });
    worker = &scene;
    scene.receive(host.initial());
    QVERIFY(!scene.videoProfile(ep).contains("tracing"));
    QSignalSpy finished(scene.actions(), &StreamingQt::LauncherActions::finished);
    window.show();
    window.requestActivate();
    QTRY_VERIFY(window.isActive());
    scene.saveVideo(ep, {{"kbps", 21000}, {"tracing", false}});
    scene.saveVrr(ep, "1,8ms,9950,120,500,1");
    scene.savePreference(ep, "overlay", true);
    QVERIFY(!confirmation());
    QTRY_COMPARE(finished.size(), 1);
    QVERIFY(finished.takeLast()[1].toBool());
    QCOMPARE(c.videoProfile(ep)["kbps"].toInt(), 21000);
    QCOMPARE(c.videoProfile(ep)["tracing"].toBool(), true);
    QVERIFY(!scene.videoProfile(ep).contains("tracing"));
    QCOMPARE(c.vrr(ep), "1,8ms,9950,120,500,1");
    QVERIFY(c.preference(ep, "overlay"));
    const QVariantMap update{{"video", QVariantMap{{"kbps", 34000}, {"fps", 90}}}};
    QVERIFY(scene.actions()->saveStream(ep, "42", update)); // no library yet
    QTRY_COMPARE(finished.size(), 1);
    QVERIFY(!finished.takeLast()[1].toBool());
    window.requestActivate();
    QTRY_VERIFY(window.isActive());
    QVERIFY(scene.run("ui-library-v3", ep, {}));
    QVERIFY(!confirmation());
    QTRY_COMPARE(last("done")["ok"], true);
    QVERIFY(scene.actions()->saveStream(ep, "42/../other", update));
    QTRY_COMPARE(finished.size(), 1);
    QVERIFY(!finished.takeLast()[1].toBool());
    QVERIFY(!scene.actions()->saveStream(ep, "42", {{"video", QVariantMap{{"tracing", true}}}}));
    window.requestActivate();
    QTRY_VERIFY(window.isActive());
    QVERIFY(scene.actions()->saveStream(ep, "42", update));
    QVERIFY(!confirmation());
    QTRY_COMPARE(finished.size(), 1);
    QVERIFY(finished.takeLast()[1].toBool());
    QCOMPARE(c.gamePatch(ep, "42")["video"].toObject()["kbps"].toInt(), 34000);
    QVERIFY(c.gamePatch("192.0.2.5", "42").isEmpty());
    QVERIFY(c.gamePatch(ep, "43").isEmpty());
    QCOMPARE(c.videoProfile(ep)["kbps"].toInt(), 21000);
    replies.clear();
    window.requestActivate();
    QTRY_VERIFY(window.isActive());
    QVERIFY(scene.run("stream", ep, {"42", "--launch", "--mode=1920x1080x60", "--bitrate=21000"}));
    QVERIFY(!confirmation());
    QTRY_COMPARE(last("done")["ok"], true);
    QFile args(path + ".args");
    QVERIFY(args.open(QIODevice::ReadOnly));
    const auto launched = args.readAll().split('\n');
    QVERIFY(launched.contains("--bitrate=34000"));
    QVERIFY(!launched.contains("--bitrate=21000"));
    QVERIFY(launched.contains("--mode=1920x1080x90"));
    QVERIFY(launched.contains("--library-host=61"));
    args.close();
    QVERIFY(args.remove());
    window.requestActivate();
    QTRY_VERIFY(window.isActive());
    QVERIFY(scene.actions()->clearGame(ep, "42"));
    QVERIFY(!confirmation());
    QTRY_COMPARE(finished.size(), 1);
    QVERIFY(finished.takeLast()[1].toBool());
    QVERIFY(c.gamePatch(ep, "42").isEmpty());
    // A value changed by a different trusted editor cannot be overwritten
    window.requestActivate();
    QTRY_VERIFY(window.isActive());
    QVERIFY(scene.actions()->saveStream(ep, {}, update));
    // Dispatch the request to the broker before racing its queued commit.
    QCoreApplication::sendPostedEvents(scene.actions(), QEvent::MetaCall);
    c.saveVideo(ep, {{"kbps", 15500}});
    QTRY_COMPARE(finished.size(), 1);
    QVERIFY(!finished.takeLast()[1].toBool());
    QCOMPARE(c.videoProfile(ep)["kbps"].toInt(), 15500);
    QCOMPARE(scene.videoProfile(ep)["kbps"].toInt(), 15500);
    // A broken pipe revokes a request before its queued write commits.
    window.requestActivate();
    QTRY_VERIFY(window.isActive());
    QVERIFY(scene.actions()->saveStream(ep, "42", update));
    QCoreApplication::sendPostedEvents(scene.actions(), QEvent::MetaCall);
    host.revoke();
    QVERIFY(!confirmation());
    QVERIFY(c.gamePatch(ep, "42").isEmpty());
    worker = nullptr;
  }

  void sceneDefaultsRefreshOnlyInheritingProfiles() {
    QWindow window;
    Client c(path);
    const QString other = "192.0.2.7";
    c.rememberPc(ep, "Inherits");
    c.rememberPc(other, "Manual");
    c.saveVideo(other, {{"kbps", 25000}, {"tracing", true}});
    StreamingQt::Discovery d(path);
    Isolated::WorkerBridge *worker = nullptr;
    Isolated::HostBridge host(c, d, &window, [&](const QJsonObject &msg) {
      replies << msg;
      if (worker) worker->receive(msg);
    }, false, path);
    Isolated::WorkerBridge scene([&](const QJsonObject &msg) { host.handle(msg); });
    worker = &scene;
    scene.receive(host.initial());
    window.show();
    window.requestActivate();
    QTRY_VERIFY(window.isActive());
    QVERIFY(scene.actions()->saveStream({}, {}, {{"video", QVariantMap{{"kbps", 35000}}}}));
    QVERIFY(!confirmation());
    QTRY_VERIFY(!scene.actions()->busy());
    QCOMPARE(scene.videoProfile({})["kbps"].toInt(), 35000);
    QCOMPARE(scene.videoProfile(ep)["kbps"].toInt(), 35000);
    QCOMPARE(scene.videoProfile(other)["kbps"].toInt(), 25000);
    QVERIFY(!scene.videoProfile(other).contains("tracing"));
    QVERIFY(!c.saveStreamPatch(ep, {{"video", QJsonObject{{"kbps", 1000000}}}}));
    window.requestActivate();
    QTRY_VERIFY(window.isActive());
    QVERIFY(scene.run("ui-library-v3", ep, {}));
    QVERIFY(!confirmation());
    QTRY_COMPARE(last("done")["ok"], true);
    QVERIFY(c.saveStreamPatch(ep, {{"video", QJsonObject{{"fpsPreset", "maximum"}, {"fps", 401}}}}, "42"));
    auto stream = QStringList{"42", "--launch", "--mode=1920x1080x120", "--vrr=0"};
    QVERIFY(c.prepareStream(ep, stream));
    const auto rates = launcherDisplayRates();
    const auto hz = rates.isEmpty() ? 401 : rates.last().toInt();
    QVERIFY(stream.contains("--mode=1920x1080x" + QString::number(hz)));
    worker = nullptr;
  }

  void approvedCalibrationUsesTrustedMeasurements() {
    QWindow window;
    Client c(path);
    c.rememberPc(ep, "PC");
    c.saveVideo(ep, {{"codec", "hevc"}, {"fpsPreset", "maximum"}});
    StreamingQt::Discovery d(path);
    Isolated::WorkerBridge *worker = nullptr;
    Isolated::HostBridge host(c, d, &window, [&](const QJsonObject &msg) {
      replies << msg;
      if (worker) worker->receive(msg);
    }, false, path);
    Isolated::WorkerBridge scene([&](const QJsonObject &msg) { host.handle(msg); });
    worker = &scene;
    scene.receive(host.initial());
    auto *calibration = scene.calibration();
    QSignalSpy saved(calibration, &Isolated::WorkerCalibration::profileApplied);
    const auto focus = [&] {
      window.show();
      window.requestActivate();
      QTRY_VERIFY(window.isActive());
    };
    focus();
    calibration->configure(ep, "61", 60, 1); // no trusted status yet
    QVERIFY(!calibration->testBandwidth());
    QSignalSpy state(&scene, &Isolated::WorkerBridge::availability);
    QVERIFY(scene.checkAddress(ep));
    QTRY_COMPARE(state.size(), 1);
    calibration->configure(ep, "62", 60, 1);
    QVERIFY(!calibration->canProbe());
    calibration->configure(ep, "61", 60, 1);
    QVERIFY(calibration->canProbe());
    QVERIFY(calibration->testBandwidth());
    QTRY_VERIFY(confirmation());
    QTest::keyClick(confirmation(), Qt::Key_Escape);
    QVERIFY(!QFileInfo::exists(path + ".calibrated"));
    QVERIFY(!calibration->testDecoder());
    focus();
    QTest::qWait(110);
    QVERIFY(calibration->testBandwidth());
    allow();
    QTRY_VERIFY(calibration->bandwidthReady());
    QCOMPARE(calibration->budget()["usable"].toInt(), 100000);
    QVERIFY(!calibration->apply(3));
    focus();
    QTest::qWait(110);
    QVERIFY(calibration->testDecoder());
    allow();
    QTRY_VERIFY(calibration->resultsReady());
    QCOMPARE(calibration->cells()[3].toMap()["wire"].toInt(), 95000);
    QCOMPARE(calibration->cells()[3].toMap()["ms"].toDouble(), 19.0);
    // An unavailable cell cannot start verification, even with a forged
    // proposal. Proofs and raw backend errors never cross the scene pipe.
    QVERIFY(calibration->apply(0));
    QVERIFY(!confirmation());
    for (const auto &m : std::as_const(replies))
      QVERIFY(!QJsonDocument(m).toJson().contains("0123456789abcdef"));
    focus();
    QTest::qWait(110);
    QVERIFY(calibration->apply(3));
    QTRY_VERIFY(confirmation());
    QCOMPARE(c.videoProfile(ep)["codec"], QString("hevc"));
    allow();
    QTRY_COMPARE(saved.size(), 1);
    QCOMPARE(c.videoProfile(ep)["kbps"].toInt(), 95000);
    QCOMPARE(scene.videoProfile(ep)["codec"], QString("pyrowave"));
    QCOMPARE(scene.videoProfile(ep)["width"].toInt(), 3840);
    QCOMPARE(scene.videoProfile(ep)["fpsPreset"], QString("fixed"));
    focus();
    QTest::qWait(110);
    QVERIFY(calibration->testBandwidth());
    QTRY_VERIFY(confirmation());
    emit c.availability(ep, "paired", "62");
    QVERIFY(!confirmation());
    QVERIFY(!calibration->canProbe());
    calibration->closeWizard();
    QFile commands(path + ".calibrated");
    QVERIFY(commands.open(QIODevice::ReadOnly));
    QCOMPARE(commands.readAll(), QByteArray("bandwidth\ndecoder\nverify\n"));
    worker = nullptr;
  }

  void libraryChangesUseValidatedContract() {
    QWindow window;
    Client c(path);
    c.rememberPc(ep, "Original");
    c.setAutoDiscovery(false);
    StreamingQt::Discovery d(path);
    Isolated::WorkerBridge *worker = nullptr;
    Isolated::HostBridge host(c, d, &window, [&](const QJsonObject &msg) {
      replies << msg;
      if (worker) worker->receive(msg);
    }, false, path);
    Isolated::WorkerBridge scene([&](const QJsonObject &msg) { host.handle(msg); });
    worker = &scene;
    scene.receive(host.initial());
    const auto focus = [&] {
      window.show();
      window.requestActivate();
      QTRY_VERIFY(window.isActive());
    };
    focus();
    scene.rememberPc(ep, "New PC");
    QTRY_COMPARE(scene.savedPcs()[ep].toString(), "New PC");
    QCOMPARE(Client(path).savedPcs()[ep].toString(), "New PC");
    focus();
    scene.setAutoDiscovery(true);
    QVERIFY(!confirmation());
    QTRY_VERIFY(scene.autoDiscovery());
    QVERIFY(Client(path).autoDiscovery());
    focus();
    QVERIFY(scene.run("ui-library-v3", ep, {}));
    QVERIFY(!confirmation());
    QTRY_COMPARE(last("done")["ok"], true);
    scene.selectApp("42");
    QTRY_COMPARE(QSettings().value("library/v1/61/selected").toString(), "42");
    focus();
    scene.setDirect("42");
    QTRY_COMPARE(scene.directApp(), "42");
    QCOMPARE(c.directApp(), "42");
    scene.setHidden("42", true);
    QTRY_VERIFY(!scene.actions()->busy());
    QVERIFY(!confirmation());
    QVERIFY(!scene.hiddenApps().contains("42"));
    focus();
    scene.setDirect({});
    QVERIFY(!confirmation());
    QTRY_VERIFY(scene.directApp().isEmpty());
    focus();
    scene.setHidden("42", true);
    QVERIFY(!confirmation());
    QTRY_VERIFY(scene.hiddenApps().contains("42"));
    QVERIFY(c.hiddenApps().contains("42"));
    focus();
    scene.setHidden("42", false);
    QVERIFY(!confirmation());
    QTRY_VERIFY(!scene.hiddenApps().contains("42"));
    focus();
    scene.forgetPc(ep);
    allow();
    QTRY_VERIFY(!scene.savedPcs().contains(ep));
    QVERIFY(!Client(path).savedPcs().contains(ep));
    QVERIFY(scene.libraryIdentity().isEmpty());
    host.handle(run("stream", {"42", "--launch"}));
    QCOMPARE(last("done")["ok"], false);
    QVERIFY(!confirmation());
    worker = nullptr;
  }

  void publicFieldsAndScopeBoundReads() {
    const auto nullable = StreamingQt::SceneProtocol::publicReply(
        {{"status", 200}, {"etag", QVariant{}}, {"content_type", QVariant{QStringLiteral("application/json")}},
         {"body", QStringLiteral("7b7d")}});
    QCOMPARE(nullable["status"].toInt(), 200);
    QVERIFY(!nullable.contains("etag"));
    QCOMPARE(nullable["content_type"].toString(), "application/json");
    const auto blocked = StreamingQt::SceneProtocol::publicConnectivity(
        "Apparently blocked: TCP 47984, UDP 48000. Check your network policy and try another network.");
    QCOMPARE(blocked["status"].toString(), "blocked");
    QCOMPARE(blocked["blocked"].toArray().size(), 2);
    QVERIFY(StreamingQt::SceneProtocol::validConnectivity(blocked));
    const auto allPorts = StreamingQt::SceneProtocol::publicConnectivity(
        "Apparently blocked: TCP 47984, TCP 47989, TCP 48010, UDP 47998, UDP 47999, UDP 48000, UDP 48010. Check your network policy and try another network.");
    QCOMPARE(allPorts["blocked"].toArray().size(), 7);
    QVERIFY(StreamingQt::SceneProtocol::publicConnectivity(
        "Apparently blocked: TCP 47984, , UDP 48000. Check your network policy and try another network.").isEmpty());
    QVERIFY(StreamingQt::SceneProtocol::publicConnectivity(
        "Apparently blocked: TCP 47984, TCP 47984. Check your network policy and try another network.").isEmpty());
    auto leaky = blocked;
    leaky["address"] = "192.0.2.1";
    QVERIFY(!StreamingQt::SceneProtocol::validConnectivity(leaky));
    QVERIFY(StreamingQt::SceneProtocol::publicConnectivity(
        "Apparently blocked: 192.0.2.1. Check your network policy and try another network.").isEmpty());
    QWindow window;
    Client c(path);
    c.rememberPc(ep, "PC");
    StreamingQt::Discovery d(path);
    Isolated::WorkerBridge *worker = nullptr;
    Isolated::HostBridge host(c, d, &window, [&](const QJsonObject &msg) {
      replies << msg;
      if (worker) worker->receive(msg);
    }, false, path);
    Isolated::WorkerBridge scene([&](const QJsonObject &msg) { host.handle(msg); });
    worker = &scene;
    scene.receive(host.initial());
    const auto focus = [&] {
      window.show();
      window.requestActivate();
      QTRY_VERIFY(window.isActive());
    };
    const QVariantMap call{{"operation", "sample"}};
    QVERIFY(!scene.peerOperation(ep, call));
    QFile extra(path + ".extended");
    QVERIFY(extra.open(QIODevice::WriteOnly));
    extra.close();
    focus();
    QVERIFY(scene.run("ui-library-v3", ep, {}));
    QVERIFY(!confirmation());
    QTRY_COMPARE(last("done")["ok"], true);
    QCOMPARE(scene.serverFields()["Hint"].toStringList(), QStringList({"one", "two"}));
    QCOMPARE(scene.serverFieldOverflow(), QStringList({"LongList"}));
    QCOMPARE(scene.launchOptions()["state"].toString(), "local");
    const auto alias = scene.launchOptions()["generation"].toString();
    QVERIFY(!alias.isEmpty());
    QVERIFY(alias != c.launchOptions()["generation"].toString());
    QVERIFY(!scene.peerOperation("192.0.2.5", call));
    for (const QVariantMap &bad : {
        QVariantMap{{"operation", "sample"}, {"write", true}},
        QVariantMap{{"operation", "sample"}, {"body", "deadbeef"}},
        QVariantMap{{"operation", "sample"}, {"url", "http://example.invalid"}},
        QVariantMap{{"operation", "sample"}, {"path", QVariantMap{{"key", "../"}}}},
        QVariantMap{{"operation", "sample\r\nwrite"}},
        QVariantMap{{"operation", "sample"}, {"query", QVariantMap{{"limit", 2147483648LL}}}},
        QVariantMap{{"operation", "sample"}, {"range", QVariantList{4, 3}}},
        QVariantMap{{"operation", "sample"}, {"range", QVariantList{0, 1048576}}},
        QVariantMap{{"operation", "sample"}, {"if_none_match", "bad\r\nheader"}}}) {
      QVERIFY(scene.peerOperation(ep, bad));
      QCOMPARE(last("done")["ok"], false);
      QVERIFY(!confirmation());
    }
    focus();
    QSignalSpy reply(&scene, &Isolated::WorkerBridge::operationReply);
    QVERIFY(scene.peerOperation(ep, call));
    QTRY_VERIFY(confirmation());
    scene.cancelPeerOperation();
    QVERIFY(!confirmation());
    QVERIFY(!QFileInfo::exists(path + ".read"));
    QTest::qWait(1020);
    focus();
    QVERIFY(scene.peerOperation(ep, call));
    allow();
    QTRY_COMPARE(reply.size(), 1);
    const auto response = reply.takeFirst()[0].toMap();
    QCOMPARE(response["status"].toInt(), 409);
    QCOMPARE(response["body"].toString(), "616263");
    QVERIFY(!response.contains("private"));
    QTRY_COMPARE(last("done")["ok"], true);
    QTest::qWait(1020);
    focus();
    const QVariantMap conditional{{"operation", "sample"}, {"if_none_match", QStringLiteral("\"v1\"")},
                                  {"range", QVariantList{0, 15}}};
    QVERIFY(scene.peerOperation(ep, conditional));
    allow();
    QTRY_COMPARE(reply.size(), 1);
    QCOMPARE(reply.takeFirst()[0].toMap()["status"].toInt(), 409);
    QTRY_COMPARE(last("done")["ok"], true);
    focus();
    QVERIFY(scene.setLaunchPreference(true));
    QVERIFY(!confirmation());
    QTRY_VERIFY(scene.launchOptions()["always"].toBool());
    QVERIFY(c.launchOptions()["always"].toBool());
    focus();
    QVERIFY(scene.setLaunchPreference(false));
    QVERIFY(!confirmation());
    QTRY_VERIFY(!scene.launchOptions()["always"].toBool());
    const QStringList launch{"42", "--launch"};
    for (const auto &bad : {
        QVariantMap{{"run", "untrusted"}}, QVariantMap{{"prepare", call}},
        QVariantMap{{"release", call}}, QVariantMap{{"values", QVariantMap{{"Mode", "--invocation=fake"}}}}}) {
      QVERIFY(scene.runWithFields("stream", ep, launch, bad));
      QCOMPARE(last("done")["ok"], false);
      QVERIFY(!confirmation());
    }
    for (const auto &bad : {QStringList{"42", "--seat=isolated:12345"},
                            QStringList{"42", "--launch", "--seat=console", "--seat=console"}}) {
      QVERIFY(scene.run("stream", ep, bad));
      QCOMPARE(last("done")["ok"], false);
      QVERIFY(!confirmation());
    }
    focus();
    QSignalSpy fields(&scene, &Isolated::WorkerBridge::startFields);
    QVERIFY(scene.runWithFields("stream", ep, launch, {{"values", QVariantMap{{"Mode", "m1"}}}}));
    allow();
    QTRY_COMPARE(fields.size(), 1);
    QCOMPARE(fields.takeFirst()[0].toMap(), scene.serverFields());
    QTRY_COMPARE(last("done")["ok"], true);
    QFile args(path + ".args");
    QVERIFY(args.open(QIODevice::ReadOnly));
    const auto bytes = args.readAll();
    QVERIFY(bytes.contains("--invocation=" + QByteArray(R"({"values":{"Mode":"m1"}})").toHex()));
    args.close();
    QVERIFY(args.remove());
    focus();
    replies.clear();
    QVERIFY(scene.run("stream", ep, {"42", "--seat=isolated"}));
    QVERIFY(!confirmation());
    QTRY_COMPARE(last("done")["ok"], true);
    QVERIFY(args.open(QIODevice::ReadOnly));
    QVERIFY(args.readAll().contains("--seat=isolated"));
    args.close();
    QVERIFY(args.remove());
    focus();
    replies.clear();
    QVERIFY(scene.run("ui-quit-session-v1", ep, {"42", "core.multiseat", "fake"}));
    QCOMPARE(last("done")["ok"], false);
    QVERIFY(!confirmation());
    QVERIFY(scene.run("ui-quit-session-v1", ep, {"42", "core.multiseat", alias}));
    allow();
    QTRY_COMPARE(last("done")["ok"], true);
    QFile output(path + ".quit");
    QVERIFY(output.open(QIODevice::ReadOnly));
    const auto line = output.readAll();
    QVERIFY(line.contains(c.launchOptions()["generation"].toString().toLatin1()));
    QVERIFY(!line.contains(alias.toLatin1()));
    QVERIFY(extra.remove());
    worker = nullptr;
  }

  void artworkStaysWithItsLibrary() {
    QList<QJsonObject> requests;
    Isolated::WorkerArtwork cache([&](const QJsonObject &request) { requests.append(request); });
    QSignalSpy ready(&cache, &Isolated::WorkerArtwork::ready);
    QVariantList games;
    for (int i = 1; i <= 66; ++i) games << QVariantMap{{"appid", QString::number(i)}};
    cache.authorize("one", 4, games);
    cache.queue("42"); // already scheduled by the host
    cache.queue("missing");
    cache.queue("65");
    cache.queue("65");
    QTRY_COMPARE(requests.size(), 1);
    QCOMPARE(requests.first().value("id").toString(), "65");
    QCOMPARE(requests.first().value("generation").toInt(), 4);
    QJsonObject image{{"id", "65"}, {"url", "data:image/png;base64,AA=="},
                      {"identity", "one"}, {"generation", 3}};
    cache.receive(image);
    QVERIFY(cache.cached("65").isEmpty());
    image["generation"] = 4;
    cache.receive(image);
    QCOMPARE(ready.size(), 1);
    QCOMPARE(cache.cached("65"), image["url"].toString());
    games[64] = QVariantMap{{"appid", "65"}, {"artworkRevision", "v2"}};
    cache.authorize("one", 5, games);
    QVERIFY(cache.cached("65").isEmpty());
    cache.authorize("two", 6, games);
    cache.receive(image);
    QVERIFY(cache.cached("65").isEmpty());
  }

  void launchOnlyForValidatedGame() {
    QWindow window;
    Client c(path);
    c.rememberPc(ep, "Test");
    StreamingQt::Discovery d(path);
    Isolated::HostBridge host(
        c, d, &window, [this](const QJsonObject &msg) { replies << msg; }, false, path);
    window.show();
    window.requestActivate();
    QTRY_VERIFY(window.isActive());
    host.handle({{"op", "check"}, {"ep", ep}});
    QTRY_COMPARE(last("availability").value("state"), "paired");
    host.handle(run("ui-library-v3"));
    QVERIFY(!confirmation());
    QTRY_COMPARE(last("done").value("ok"), true);
    QCOMPARE(last("snapshot").value("identity"), "61");
    QCOMPARE(last("snapshot").value("games").toArray().size(), 1);
    for (auto request : {run("stream", {"42", "--launch", "--trace-dir=/tmp"}),
                         run("stream", {"42", "--resume"}), run("stream", {"43", "--launch"}),
                         run("stream", {"42", "--launch", "--invocation=1"}), run("pair", {"--unsafe"})}) {
      replies.clear();
      host.handle(request);
      QCOMPARE(last("done").value("ok"), false);
      QVERIFY(!confirmation());
    }
    QVERIFY(!QFileInfo::exists(path + ".args"));
    window.requestActivate();
    QTRY_VERIFY(window.isActive());
    host.handle(run("stream", {"42", "--launch", "--stats"}));
    QVERIFY(!confirmation());
    QTRY_COMPARE(last("done").value("ok"), true);
    QCOMPARE(last("streamConnected").value("op"), "streamConnected");
    QFile args(path + ".args");
    QVERIFY(args.open(QIODevice::ReadOnly));
    QCOMPARE(args.readAll(), QByteArray("stream\n192.0.2.4\n42\n--launch\n--stats\n--library-host=61\n--"
                                        "launcher-pipe\n--managed-plugins\n"));
  }
};

int main(int argc, char **argv) {
  if (qEnvironmentVariableIsSet("TSUKI_BRIDGE_FIXTURE")) {
    QCoreApplication app(argc, argv);
    return BridgeFixture::run();
  }
  qputenv("QT_QPA_PLATFORM", "offscreen");
  qputenv("QML_DISABLE_DISK_CACHE", "1");
  QGuiApplication app(argc, argv);
  IsolatedBridgeTest test;
  return QTest::qExec(&test, argc, argv);
}
#include "test_isolated_bridge.moc"
