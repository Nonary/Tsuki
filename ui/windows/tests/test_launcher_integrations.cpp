#include "../launcherpreferences.h"
#include "../launcherupdates.h"
#include "../../../sdk/client/qt/coreupdates.h"
using StreamingQt::CoreUpdates;
#include <QQmlComponent>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTemporaryDir>
#include <QScopedValueRollback>
#include <QScopeGuard>
#include <QtTest>
#include <cstdio>

// Exercise the real request/reply path without sending traffic outside the
// test.
class ReleaseNetwork : public QNetworkAccessManager {
public:
  const quint16 port;
  QList<QNetworkRequest> requests;
  explicit ReleaseNetwork(quint16 port) : port(port) {}

protected:
  QNetworkReply *createRequest(Operation op, const QNetworkRequest &request,
                               QIODevice *upload) override {
    requests.append(request);
    auto local = request.url();
    local.setScheme("http");
    local.setHost("127.0.0.1");
    local.setPort(port);
    auto redirected = request;
    redirected.setUrl(local);
    return QNetworkAccessManager::createRequest(op, redirected, upload);
  }
};

class ReleaseServer : public QTcpServer {
public:
  QList<QByteArray> responses;
  ReleaseServer() {
    connect(this, &QTcpServer::newConnection, this, [this] {
      auto socket = nextPendingConnection();
      connect(socket, &QTcpSocket::disconnected, socket, &QObject::deleteLater);
      connect(socket, &QTcpSocket::readyRead, socket, [this, socket] {
        if (!socket->peek(16384).contains("\r\n\r\n"))
          return;
        socket->readAll();
        if (responses.isEmpty())
          return;
        socket->write(responses.takeFirst());
        socket->disconnectFromHost();
      });
    });
  }
  void payload(const QByteArray &body, const QByteArray &status = "200 OK",
               const QByteArray &headers = {}) {
    responses.append(
        "HTTP/1.1 " + status +
        "\r\nContent-Type: application/json\r\nConnection: close\r\n" +
        headers + "Content-Length: " + QByteArray::number(body.size()) +
        "\r\n\r\n" + body);
  }
  void releases(const QJsonArray &items) {
    payload(QJsonDocument(items).toJson(QJsonDocument::Compact));
  }
};

static QJsonObject release(QString version, bool pre = false,
                           QString arch = "x64", QString state = "uploaded",
                           bool draft = false) {
  return {{"draft", draft},
          {"prerelease", pre},
          {"tag_name", "v" + version},
          {"assets",
           QJsonArray{QJsonObject{
               {"state", state},
               {"size", 10},
               {"name",
                QString("Tsuki-%1-%2-%3.zip").arg(LauncherUpdates::platformName(), arch, version)}}}}};
}

class LauncherIntegrations : public QObject {
  Q_OBJECT
  QTemporaryDir settings;
private slots:
  void initTestCase() {
    QVERIFY(settings.isValid());
    QCoreApplication::setOrganizationName("Tsuki-tests");
    QSettings::setDefaultFormat(QSettings::IniFormat);
    for (auto scope : {QSettings::UserScope, QSettings::SystemScope})
      QSettings::setPath(QSettings::IniFormat, scope, settings.path());
  }
  void init() { QSettings().clear(); }

  void sceneDefaultsRespectSavedChoices() {
    QQmlEngine engine;
    const auto custom = LauncherDefaults::parse(R"({
      "version":1, "displayMode":"maximized", "controllerFullscreen":false,
      "recentLimit":8, "reducedMotion":true, "languages":[{"key":"en","label":"English"}]
    })");
    QCOMPARE(custom.recentLimit, 8);
    QVERIFY(custom.reducedMotion);
    QCOMPARE(LauncherPreferences::systemLanguage({"pt-BR"}, custom), "en");
    LauncherPreferences prefs(engine, {}, custom);
    QCOMPARE(prefs.displayMode(), "maximized");
    QVERIFY(!prefs.controllerFullscreen());
    prefs.setDisplayMode("fullscreen");
    prefs.setControllerFullscreen(true);
    LauncherPreferences next(engine, {}, custom);
    QCOMPARE(next.displayMode(), "fullscreen");
    QVERIFY(next.controllerFullscreen());
    QVERIFY(LauncherDefaults::parse(R"({"version":2})").languages.isEmpty());
    QVERIFY(LauncherDefaults::parse(R"({"version":1,"languages":[
            {"key":"en","label":"English"},{"key":"en","label":"duplicate"}]})").languages.isEmpty());
  }

  void coreSandboxPreference() {
    QQmlEngine engine;
    QSettings().setValue("launcher/v1/sandboxedPlugins", false);
    QSettings().setValue(coreSandboxKey, "");
    LauncherPreferences prefs(engine);
    QVERIFY(prefs.sandboxCorePlugins());
    QVERIFY(prefs.activeCoreSandbox());
    QSignalSpy changed(&prefs, &LauncherPreferences::sandboxCorePluginsChanged);
    prefs.setSandboxCorePlugins(false);
    prefs.setSandboxCorePlugins(false);
    QCOMPARE(changed.size(), 1);
    LauncherPreferences saved(engine);
    QVERIFY(!saved.sandboxCorePlugins());
    QVERIFY(saved.activeCoreSandbox());
    saved.setSandboxCorePlugins(true);
    QVERIFY(saved.sandboxCorePlugins());
  }

  void explicitPluginPermissions() {
    QQmlEngine engine;
    LauncherPreferences prefs(engine);
    QSettings profile;
    profile.setFallbacksEnabled(false);
    const auto guest = "launcher/v1/pluginGuestAdmin";
    const auto gpu = "launcher/v1/pluginGpu";
    const auto draw = "launcher/v1/drawGpu";
    const auto pci = QStringLiteral("0000:00:02.0");
#ifdef Q_OS_WIN
    const auto assignment = QStringLiteral("core.video-draw.panel=hardware");
#else
    const auto assignment = QStringLiteral("core.video-draw.panel=") + pci;
#endif
    // Inspect the exact environment that would be sent to a child, without
    // creating a guest namespace, opening a device or starting a process.
#if defined(Q_OS_LINUX) || defined(Q_OS_WIN)
    QScopedValueRollback<bool> ready(localFilterWorkersReady, true);
    auto workerEnvironment = [] {
      QProcess process;
      configurePluginWorker(process, true);
      return process.processEnvironment();
    };
#endif
    QSettings inherited(QSettings::IniFormat, QSettings::UserScope, profile.organizationName());
    inherited.setValue(coreSandboxKey, false);
    inherited.setValue(guest, true);
    inherited.setValue(gpu, pci);
    inherited.setValue(draw, assignment);
    QVERIFY(QSettings().value(guest).toBool());
    QVERIFY(prefs.sandboxCorePlugins());
    QVERIFY(!prefs.pluginGuestAdmin());
    QVERIFY(prefs.pluginGpu().isEmpty());
    QVERIFY(prefs.drawGpu().isEmpty());
#if defined(Q_OS_LINUX) || defined(Q_OS_WIN)
    QVERIFY(!workerEnvironment().contains("STREAMING_DRAW_GPU"));
#endif
#ifdef Q_OS_LINUX
    QVERIFY(!workerEnvironment().contains("STREAMING_PLUGIN_GPU"));
#endif

    profile.setValue(coreSandboxKey, QByteArray("false"));
    profile.setValue(gpu, pci.toUtf8());
    profile.setValue(draw, assignment.toUtf8());
    QVERIFY(prefs.sandboxCorePlugins());
    QVERIFY(prefs.pluginGpu().isEmpty());
    QVERIFY(prefs.drawGpu().isEmpty());
#if defined(Q_OS_LINUX) || defined(Q_OS_WIN)
    QVERIFY(!workerEnvironment().contains("STREAMING_DRAW_GPU"));
#endif
#ifdef Q_OS_LINUX
    QVERIFY(!workerEnvironment().contains("STREAMING_PLUGIN_GPU"));
#endif
    for (const auto &bad : QVariantList{1, "1", "yes", "TRUE", "true ", QByteArray("true")}) {
      profile.setValue(guest, bad);
      QVERIFY(!prefs.pluginGuestAdmin());
    }
    profile.setValue(coreSandboxKey, QStringLiteral("false"));
    profile.setValue(guest, QStringLiteral("true"));
    profile.setValue(gpu, pci);
    profile.setValue(draw, assignment);
    QVERIFY(!prefs.sandboxCorePlugins());
    QVERIFY(prefs.pluginGuestAdmin());
    QCOMPARE(prefs.pluginGpu(), pci);
#if defined(Q_OS_LINUX) || defined(Q_OS_WIN)
    QCOMPARE(prefs.drawGpu(), assignment);
    QCOMPARE(workerEnvironment().value("STREAMING_DRAW_GPU"), assignment);
#endif
#ifdef Q_OS_LINUX
    QCOMPARE(workerEnvironment().value("STREAMING_PLUGIN_GPU"), pci);
    QVERIFY(!workerEnvironment().contains("STREAMING_PLUGIN_GUEST_ADMIN"));
#endif
    prefs.setPluginGuestAdmin(false);
    QVERIFY(!prefs.pluginGuestAdmin());
    prefs.setPluginGuestAdmin(true);
    QVERIFY(prefs.pluginGuestAdmin());
    LauncherPreferences isolated(engine, {}, LauncherDefaults::load(), true);
    QVERIFY(isolated.sandboxCorePlugins());
    QVERIFY(!isolated.pluginGuestAdmin());
    QVERIFY(isolated.pluginGpu().isEmpty());
    QVERIFY(isolated.drawGpu().isEmpty());
    inherited.remove("launcher");
  }

#if defined(Q_OS_LINUX) || defined(Q_OS_WIN)
  void isolatedShaderFileReview() {
    QQmlEngine engine;
    LauncherPreferences prefs(engine);
    LauncherPreferences isolated(engine, {}, LauncherDefaults::load(), true);
    StreamingQt::PermissionSettings profile;
    const auto id = "core.video-draw.t" + QUuid::createUuid().toString(QUuid::WithoutBraces);
    const QDir plugins(QDir::cleanPath(QFileInfo(launcherBackendPath()).absolutePath() + "/core-plugins"));
    const bool created = !plugins.exists();
    if (created) QVERIFY(QDir().mkdir(plugins.path()));
    const auto clean = qScopeGuard([&] { if (created) QDir().rmdir(plugins.path()); });
#ifdef Q_OS_WIN
    const auto grant = id + "=hardware";
    QFile image(plugins.filePath(id + ".dll"));
    const auto magic = QByteArray("MZ");
#else
    const auto grant = id + "=0000:00:02.0";
    QFile image(plugins.filePath(id + ".so"));
    const auto magic = QByteArray("\177ELF");
#endif
    QVERIFY(image.open(QIODevice::WriteOnly | QIODevice::NewOnly));
    const auto remove = qScopeGuard([&] { image.remove(); });
    QVERIFY(image.write(magic + QByteArray(64, 'i')) > 64);
    image.close();
    QFile file(settings.filePath("my shader.dll"));
    QVERIFY(file.open(QIODevice::WriteOnly));
    QCOMPARE(file.write("MZ" + QByteArray(64, 'd')), 66);
    file.close();
    const auto resource = QUrl::fromLocalFile(file.fileName());
    auto prepare = [&] { return prefs.prepareDrawResources(id, resource, {}); };
    QVERIFY(prepare().isEmpty());
    profile.setValue("launcher/v1/drawGpu", grant);
    QVERIFY(isolated.prepareDrawResources(id, resource, {}).isEmpty());
    const auto first = prepare();
    QVERIFY(!first.isEmpty());
    QVERIFY(prefs.drawResourceOwner().isEmpty());
    prefs.cancelDrawResources();
    QVERIFY(!prefs.saveDrawResources(first));
    const auto changed = prepare();
    QVERIFY(file.open(QIODevice::Append));
    QCOMPARE(file.write("x"), 1);
    file.close();
    QVERIFY(!prefs.saveDrawResources(changed));
    QVERIFY(prefs.drawResourceOwner().isEmpty());
    const auto pending = prepare();
    profile.remove("launcher/v1/drawGpu");
    QVERIFY(!prefs.saveDrawResources(pending));
    profile.setValue("launcher/v1/drawGpu", grant);
    const auto confirmed = prepare();
    QVERIFY(!isolated.saveDrawResources(confirmed));
    QVERIFY(prefs.saveDrawResources(confirmed));
    QVERIFY(!prefs.saveDrawResources(confirmed));
    QVERIFY(isolated.drawResourceOwner().isEmpty());
    QVERIFY(!isolated.forgetDrawResources());
    QCOMPARE(prefs.drawResourceOwner(), id);
    QVERIFY(prefs.forgetDrawResources());
    QVERIFY(prefs.drawResourceOwner().isEmpty());
    QVERIFY(prefs.saveDrawResources(prepare()));
    prefs.setDrawGpu({});
    QVERIFY(!profile.contains(StreamingQt::DrawResources::key));
  }
#endif

  void languageAndWindowPreferences() {
    QQmlEngine engine;
    {
      LauncherPreferences prefs(engine);
      QCOMPARE(prefs.language(), "auto");
      QCOMPARE(prefs.displayMode(), "windowed");
      QVERIFY(prefs.controllerFullscreen());
      QCOMPARE(prefs.languages().size(), 31);
      QSet<QString> ids;
      for (const auto &choice : prefs.languages()) {
        const auto id = choice.toMap().value("key").toString();
        QVERIFY(!ids.contains(id));
        ids.insert(id);
        prefs.setLanguage(id);
        QCOMPARE(prefs.language(), id);
        if (id != "en") {
          for (const auto label : {"Theme", "Change the appearance of the launcher.",
                                   "Language", "Automatic", "GUI display mode",
                                   "Windowed", "Maximized", "Fullscreen"})
            QVERIFY2(QCoreApplication::translate("InterfaceSettings", label) !=
                         QString::fromLatin1(label),
                     qPrintable(id + ": " + label));
        }
      }
      QCOMPARE(LauncherPreferences::systemLanguage({"sv-SE", "en"}), "sv");
      QCOMPARE(LauncherPreferences::systemLanguage({"zh-Hant-HK"}), "zh_TW");
      QCOMPARE(LauncherPreferences::systemLanguage({"zh-Hans-SG"}), "zh_CN");
      QCOMPARE(LauncherPreferences::systemLanguage({"pt-BR"}), "pt_BR");
      QCOMPARE(LauncherPreferences::systemLanguage({"en", "de"}), "en");
      prefs.setLanguage("en");
      QQmlComponent picker(&engine, QUrl("qrc:/InterfaceSettings.qml"));
      auto ui = std::unique_ptr<QObject>(picker.createWithInitialProperties(
          {{"preferences", QVariant::fromValue(&prefs)}}));
      QVERIFY2(ui, qPrintable(picker.errorString()));
      auto choice = ui->findChild<QObject *>("launcherLanguage");
      QVERIFY(choice);
      QCOMPARE(choice->property("count").toInt(), 32);
      QCOMPARE(choice->property("currentValue").toString(), "en");
      QQmlComponent item(&engine);
      item.setData("import QtQuick\nText { text: qsTr(\"Language\") }", QUrl());
      auto qml = std::unique_ptr<QObject>(item.create());
      QVERIFY2(qml, qPrintable(item.errorString()));
      QCOMPARE(qml->property("text").toString(), "Language");
      prefs.setLanguage("de");
      QTRY_COMPARE(qml->property("text").toString(), "Sprache");
      QCOMPARE(choice->property("currentText").toString(), "Deutsch");
      prefs.setLanguage("../../oops");
      QCOMPARE(prefs.language(), "de");
      prefs.setDisplayMode("maximized");
      prefs.setDisplayMode("invalid");
      prefs.setControllerFullscreen(false);
    }
    LauncherPreferences restored(engine);
    QCOMPARE(restored.language(), "de");
    QCOMPARE(restored.displayMode(), "maximized");
    QVERIFY(!restored.controllerFullscreen());
  }

  void permissionHold() {
    CoreUpdates updates(QCoreApplication::applicationFilePath());
    QQmlEngine engine;
    QQmlComponent pane(&engine, QUrl("qrc:/CoreUpdateSettings.qml"));
    auto ui = std::unique_ptr<QObject>(pane.createWithInitialProperties(
        {{"updater", QVariant::fromValue(&updates)}}));
    QVERIFY2(ui, qPrintable(pane.errorString()));
    qputenv("TEST_HOLD_UPDATE", "1");
    updates.start();
    QTRY_VERIFY(updates.operation().isEmpty());
    qunsetenv("TEST_HOLD_UPDATE");
    const auto notice = ui->property("notice").toString();
    QVERIFY(notice.contains("Auto-update paused for client.video.hud"));
    QVERIFY(notice.contains("permissions changed"));
    QVERIFY(updates.selections().isEmpty());
    QVERIFY(!updates.run("approve", "wrong"));
    QVERIFY(ui->setProperty("selectedId", "client.video.hud"));
    auto *install = ui->findChild<QObject *>("coreUpdateInstall");
    QVERIFY(install);
    QCOMPARE(install->property("text").toString(), "Approve and update");
    QVERIFY(QMetaObject::invokeMethod(install, "clicked"));
    QTRY_VERIFY(updates.operation().isEmpty());
    QCOMPARE(updates.selections(), QStringList{"client.video.hud"});
  }

  void coreModuleUpdates() {
    CoreUpdates updates(QCoreApplication::applicationFilePath());
    QQmlEngine engine;
    QQmlComponent pane(&engine, QUrl("qrc:/CoreUpdateSettings.qml"));
    auto ui = std::unique_ptr<QObject>(pane.createWithInitialProperties(
        {{"updater", QVariant::fromValue(&updates)}}));
    QVERIFY2(ui, qPrintable(pane.errorString()));
    auto *check = ui->findChild<QObject *>("coreUpdateCheck");
    auto *install = ui->findChild<QObject *>("coreUpdateInstall");
    auto *rollback = ui->findChild<QObject *>("coreUpdateRollback");
    auto *version = ui->findChild<QObject *>("coreUpdateVersions");
    auto *target = ui->findChild<QObject *>("coreUpdateTarget");
    QVERIFY(check && install && rollback && version && target);

    updates.start();
    QVERIFY(!updates.run("update"));
    QTRY_VERIFY(updates.operation().isEmpty());
    QVERIFY(updates.error().isEmpty());
    QCOMPARE(target->property("count").toInt(), 2);
    QVERIFY(!install->property("enabled").toBool());
    QVERIFY(!updates.run("update", "client.unknown"));
    QVERIFY(!updates.run("rollback"));
    QVERIFY(!updates.run("policy", "other"));
    QVERIFY(QMetaObject::invokeMethod(check, "clicked"));
    QTRY_VERIFY(install->property("enabled").toBool());
    QVERIFY(ui->property("notice").toString().contains("available"));
    QVERIFY(version->property("text").toString().contains("2.0.0"));
    QVERIFY(target->setProperty("currentIndex", 1));
    QVERIFY(QMetaObject::invokeMethod(target, "activated", Q_ARG(int, 1)));
    QCOMPARE(ui->property("selectedId").toString(), "client.video.hud");
    QVERIFY(!rollback->property("visible").toBool());
    QVERIFY(QMetaObject::invokeMethod(install, "clicked"));
    QTRY_VERIFY(rollback->property("visible").toBool());
    QVERIFY(version->property("text").toString().contains("Selected 2.0.0"));
    QCOMPARE(updates.selections(), QStringList{"client.video.hud"});
    QVERIFY(QMetaObject::invokeMethod(rollback, "clicked"));
    QTRY_VERIFY(!rollback->property("visible").toBool());
    QVERIFY(version->property("text").toString().contains("Selected 1.0.0"));

    const auto previous = updates.report();
    QVERIFY(updates.run("status")); // Fixture sends a malformed reply.
    QTRY_VERIFY(!updates.error().isEmpty());
    QCOMPARE(updates.report(), previous);
    QVERIFY(updates.run("policy", "check"));
    QTRY_VERIFY(updates.operation().isEmpty());
    QVERIFY(updates.error().isEmpty());
    // The immediate tick after policy acknowledgement refreshes the report.
    QCOMPARE(updates.report().value("last_check").toInt(), 42);
    CoreUpdates missing(settings.path() + "/missing-backend");
    missing.start();
    QTRY_VERIFY(!missing.error().isEmpty());
    QVERIFY(missing.operation().isEmpty());
  }

  void coreModuleChannels() {
    CoreUpdates updates(QCoreApplication::applicationFilePath());
    QQmlEngine engine;
    QQmlComponent pane(&engine, QUrl("qrc:/CoreUpdateSettings.qml"));
    auto ui = std::unique_ptr<QObject>(pane.createWithInitialProperties(
        {{"updater", QVariant::fromValue(&updates)}}));
    QVERIFY2(ui, qPrintable(pane.errorString()));
    auto *channel = ui->findChild<QObject *>("coreUpdateChannel");
    auto *details = ui->findChild<QObject *>("coreUpdateChannelDetails");
    QVERIFY(channel && details);
    updates.start(); // This fixture starts with an operator-managed source.
    QTRY_VERIFY(updates.operation().isEmpty());
    QVERIFY(!channel->property("visible").toBool());
    QVERIFY(!details->property("visible").toBool());
    QVERIFY(!updates.run("channel", "pre-release"));

    // Switch to the fixture's GitHub inventory with automatic updates off.
    QVERIFY(updates.run("policy", "off"));
    QTRY_VERIFY(channel->property("visible").toBool());
    QCOMPARE(channel->property("currentText").toString(), "Stable");
    QCOMPARE(channel->property("count").toInt(), 2);
    QVERIFY(details->property("visible").toBool());
    QVERIFY(!updates.run("channel", "canary"));
    const QStringList names{"stable", "pre-release"};
    for (const int index : {1, 0}) {
      QVERIFY(channel->setProperty("currentIndex", index));
      QVERIFY(QMetaObject::invokeMethod(channel, "activated", Q_ARG(int, index)));
      QTRY_VERIFY(updates.operation().isEmpty());
      QVERIFY(updates.error().isEmpty());
      QCOMPARE(updates.report().value("channel").toString(), names[index]);
      QCOMPARE(channel->property("currentIndex").toInt(), index);
      QCOMPARE(updates.report().value("mode").toString(), "off");
    }
    QVERIFY(updates.run("check")); // Return to the custom feed fixture.
    QTRY_VERIFY(!channel->property("visible").toBool());
    QVERIFY(!updates.run("channel", "stable"));
  }

  void automaticReleaseChecks() {
    ReleaseServer server;
    QVERIFY(server.listen(QHostAddress::LocalHost));
    ReleaseNetwork network(server.serverPort());
    LauncherUpdates updates(network, "owner/Tsuki", "1.0.0", "x64");
    QVERIFY(updates.automaticChecks());
    const QJsonArray items{release("1.1.0"), release("1.2.0-beta", true)};
    server.releases(items);
    updates.start();
    updates.start();
    QTRY_COMPARE(updates.pendingVersion(), "1.1.0");
    QCOMPARE(network.requests.size(), 1);
    server.releases(items);
    updates.setNotifyPrereleases(true);
    QTRY_COMPARE(updates.pendingVersion(), "1.2.0-beta");
    updates.setAutomaticChecks(false);
    LauncherUpdates next(network, "owner/Tsuki", "1.0.0", "x64");
    next.start();
    QVERIFY(!next.automaticChecks());
    QCOMPARE(network.requests.size(), 2);
    server.releases(items);
    next.check();
    QTRY_COMPARE(next.pendingVersion(), "1.2.0-beta");
  }

  void releasesAndBrowserHandoff() {
    ReleaseServer server;
    QVERIFY(server.listen(QHostAddress::LocalHost));
    ReleaseNetwork network(server.serverPort());
    QList<QUrl> opened;
    bool browserOk = true;
    auto browser = [&](const QUrl &u) {
      opened.append(u);
      return browserOk;
    };
    LauncherUpdates updates(network, "owner/Tsuki", "7.0.0-dev.2", "x64",
                            browser);
    QVERIFY(!updates.notifyPrereleases());
    updates.setNotifyPrereleases(true);
    QQmlEngine engine;
    QQmlComponent about(&engine, QUrl("qrc:/AboutSettings.qml"));
    auto qml = std::unique_ptr<QObject>(about.createWithInitialProperties(
        {{"updates", QVariant::fromValue(&updates)}}));
    QVERIFY2(qml, qPrintable(about.errorString()));
    auto check = qml->findChild<QObject *>("launcherUpdate");
    auto dismiss = qml->findChild<QObject *>("launcherDismissUpdate");
    QVERIFY(check && dismiss);
    QCOMPARE(check->property("text").toString(), "Check for updates");
    QVERIFY(updates.openSetupGuide());
    QCOMPARE(opened.last(), QUrl("https://github.com/moonlight-stream/"
                                 "moonlight-docs/wiki/Setup-Guide"));
    QVERIFY(updates.openCommunity());
    QCOMPARE(opened.last(), QUrl("https://moonlight-stream.org/discord"));
    auto items = QJsonArray{release("7.4.0", false, "x64", "uploaded", true),
                            release("7.3.0", false, "x86"),
                            release("7.2.0", false, "x64", "new"),
                            release("7.0.0"),
                            release("7.1.0-nightly.2", true),
                            release("7.1.0-nightly.10", true),
                            release("7.0.0-dev.1", true)};
    server.releases(items);
    updates.check();
    QCOMPARE(updates.state(), LauncherUpdates::Checking);
    QCOMPARE(check->property("text").toString(), "Checking for updates…");
    updates.check();
    QCOMPARE(network.requests.size(), 1);
    QCOMPARE(network.requests.first().url(),
             QUrl("https://api.github.com/repos/owner/Tsuki/"
                  "releases?per_page=100&page=1"));
    QTRY_COMPARE(updates.state(), LauncherUpdates::Available);
    QCOMPARE(updates.pendingVersion(), "7.1.0-nightly.10");
    QCOMPARE(check->property("text").toString(),
             "Download update 7.1.0-nightly.10");
    browserOk = false;
    QVERIFY(!updates.openDownload());
    QCOMPARE(updates.state(), LauncherUpdates::Available);
    browserOk = true;
    QVERIFY(updates.openDownload());
    QCOMPARE(opened.last(), QUrl("https://github.com/owner/Tsuki/releases/"
                                 "tag/v7.1.0-nightly.10"));
    QCOMPARE(updates.pendingVersion(), "7.1.0-nightly.10");
    updates.dismiss();
    QCOMPARE(updates.state(), LauncherUpdates::Dismissed);
    QVERIFY(!updates.openDownload());
    LauncherUpdates recreated(network, "owner/Tsuki", "7.0.0-dev.2", "x64",
                              browser);
    server.releases(items);
    recreated.check();
    QTRY_COMPARE(recreated.state(), LauncherUpdates::Dismissed);
    items.append(release("7.1.0-nightly.11", true));
    server.releases(items);
    recreated.check();
    QTRY_COMPARE(recreated.pendingVersion(), "7.1.0-nightly.11");
    recreated.setNotifyPrereleases(false);
    QCOMPARE(recreated.state(), LauncherUpdates::Idle);
    server.releases(items);
    recreated.check();
    QTRY_COMPARE(recreated.pendingVersion(), "7.0.0");
  }

  void tsukiSetupAndPreview() {
    ReleaseServer server;
    QVERIFY(server.listen(QHostAddress::LocalHost));
    ReleaseNetwork network(server.serverPort());
    auto installer = [](QString version, bool preview) {
      auto item = release(version, preview);
      item["assets"] = QJsonArray{QJsonObject{{"name", "TsukiSetup.exe"},
                                             {"state", "uploaded"}, {"size", 42}}};
      return item;
    };
    const QJsonArray items{installer("1.1.0", false), installer("1.2.0-rc.1", true)};
    QUrl opened;
    LauncherUpdates win(network, "Nonary/Tsuki", "1.0.0", "x64",
                        [&](const QUrl &url) { opened = url; return true; }, "Windows");
    win.setNotifyPrereleases(false);
    server.releases(items);
    win.check();
    QTRY_COMPARE(win.pendingVersion(), "1.1.0");
    QVERIFY(win.openDownload());
    QCOMPARE(opened, QUrl("https://github.com/Nonary/Tsuki/releases/tag/v1.1.0"));
    win.setNotifyPrereleases(true);
    server.releases(items);
    win.check();
    QTRY_COMPARE(win.pendingVersion(), "1.2.0-rc.1");
    QVERIFY(win.openDownload());
    QCOMPARE(opened, QUrl("https://github.com/Nonary/Tsuki/releases/tag/v1.2.0-rc.1"));
    LauncherUpdates arm(network, "Nonary/Tsuki", "1.0.0", "arm64", {}, "Windows");
    server.releases(items);
    arm.check();
    QTRY_COMPARE(arm.state(), LauncherUpdates::Current);
    LauncherUpdates linuxBuild(network, "Nonary/Tsuki", "1.0.0", "x64", {}, "Linux");
    server.releases(items);
    linuxBuild.check();
    QTRY_COMPARE(linuxBuild.state(), LauncherUpdates::Current);
  }

  void failureAndRetry() {
    ReleaseServer server;
    QVERIFY(server.listen(QHostAddress::LocalHost));
    ReleaseNetwork network(server.serverPort());
    LauncherUpdates unconfigured(network, "", "7.0.0", "x64");
    unconfigured.check();
    QCOMPARE(unconfigured.state(), LauncherUpdates::Unconfigured);
    QVERIFY(network.requests.isEmpty());
    LauncherUpdates updates(network, "owner/Tsuki", "7.0.0", "x64");
    server.payload("[]", "302 Found", "Location: http://127.0.0.1/\r\n");
    updates.check();
    QTRY_COMPARE(updates.state(), LauncherUpdates::Failed);
    QCOMPARE(network.requests.size(), 1);
    for (const auto &body : {QByteArray("not JSON"), QByteArray("[{}]"),
                             QByteArray(2200000, 'x')}) {
      server.payload(body);
      updates.check();
      QTRY_COMPARE(updates.state(), LauncherUpdates::Failed);
    }
    server.payload("[]", "403 Forbidden");
    updates.check();
    QTRY_COMPARE(updates.state(), LauncherUpdates::Failed);
    server.releases(
        {release("6.9.0"), release("7.0.0"), release("7.0.0-dev.100", true)});
    updates.check();
    QTRY_COMPARE(updates.state(), LauncherUpdates::Current);
    QJsonArray page;
    for (int i = 0; i < 100; ++i)
      page.append(release("6.9." + QString::number(i)));
    server.releases(page);
    server.releases({release("7.0.1")});
    updates.check();
    QTRY_COMPARE(updates.pendingVersion(), "7.0.1");
    QVERIFY(network.requests.last().url().query().endsWith("page=2"));
  }
};
// Use this executable as a cross-platform companion fixture. Reject any extra
// arguments so both per-module and all-module requests test the actual wire.
static int moduleFixture(const QStringList &args) {
  if (args == QStringList{"status"}) {
    std::puts("{}");
    return 0;
  }
  const bool hold = qEnvironmentVariableIsSet("TEST_HOLD_UPDATE");
  const bool installed = args == QStringList{"update", "client.video.hud"} ||
                         args == QStringList{"approve", "client.video.hud:review"};
  const bool offer = args == QStringList{"check"};
  const bool rollback = args == QStringList{"rollback", "client.video.hud"};
  const bool policy = args == QStringList{"policy", "check"};
  const bool channels = args == QStringList{"policy", "off"} ||
                        (args.size() == 2 && args.first() == "channel" &&
                         QStringList{"stable", "pre-release"}.contains(args.last()));
  if (!installed && !offer && !rollback && !policy && !channels && args != QStringList{"tick"})
    return 3;
  const QJsonObject row{
      {"id", "client.video.hud"}, {"configured", true}, {"bundled", "1.0.0"},
      {"selected", installed ? "2.0.0" : "1.0.0"}, {"can_rollback", installed},
      {"changed", installed || rollback}, {"error", QJsonValue::Null},
      {"approval", hold ? QJsonValue("client.video.hud:review") : QJsonValue(QJsonValue::Null)},
      {"available", hold || offer ? QJsonValue("2.0.0") : QJsonValue(QJsonValue::Null)}};
  const auto channel = args.last() == "off" ? QStringLiteral("stable") : args.last();
  const QJsonObject report{
      {"channel", channels ? QJsonValue(channel) : QJsonValue(QJsonValue::Null)},
      {"mode", channels ? "off" : hold ? "install" : "check"}, {"last_check", policy ? 0 : 42},
      {"next_check", 12345}, {"modules", QJsonArray{row}}};
  std::puts(QJsonDocument(report).toJson(QJsonDocument::Compact).constData());
  return 0;
}

int main(int argc, char **argv) {
  QGuiApplication app(argc, argv);
  if (app.arguments().mid(1, 2) == QStringList{"modules", "updater"})
    return moduleFixture(app.arguments().mid(3));
  LauncherIntegrations suite;
  return QTest::qExec(&suite, argc, argv);
}
#include "test_launcher_integrations.moc"
