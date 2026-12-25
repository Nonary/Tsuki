#include "../launcherpreferences.h"
#include "../launcherupdates.h"
#include <QQmlComponent>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTemporaryDir>
#include <QtTest>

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
#ifdef Q_OS_MACOS
  const auto name = QString("Tsuki-macOS-%1-%2.dmg").arg(arch, version);
#elif defined(Q_OS_LINUX)
  const auto name = QString("Tsuki-Linux-%1-%2.%3").arg(
      arch, version, qEnvironmentVariableIsSet("FLATPAK_ID") ? "flatpak" : "AppImage");
#else
  const auto name = QString("Tsuki-Windows-%1-%2-portable.zip").arg(arch, version);
#endif
  return {{"draft", draft},
          {"prerelease", pre},
          {"tag_name", "v" + version},
          {"assets",
           QJsonArray{QJsonObject{
               {"state", state},
               {"size", 10},
               {"name", name}}}}};
}

class LauncherIntegrations : public QObject {
  Q_OBJECT
  QTemporaryDir settings;
private slots:
  void initTestCase() {
    QVERIFY(settings.isValid());
    QCoreApplication::setOrganizationName("Moonlight7-tests");
    QSettings::setDefaultFormat(QSettings::IniFormat);
    QSettings::setPath(QSettings::IniFormat, QSettings::UserScope,
                       settings.path());
  }
  void init() { QSettings().clear(); }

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
    LauncherUpdates updates(network, "owner/Moonlight7", "7.0.0-dev.2", "x64",
                            browser);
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
             QUrl("https://api.github.com/repos/owner/Moonlight7/"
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
    QCOMPARE(opened.last(), QUrl("https://github.com/owner/Moonlight7/releases/"
                                 "tag/v7.1.0-nightly.10"));
    QCOMPARE(updates.pendingVersion(), "7.1.0-nightly.10");
    updates.dismiss();
    QCOMPARE(updates.state(), LauncherUpdates::Dismissed);
    QVERIFY(!updates.openDownload());
    LauncherUpdates recreated(network, "owner/Moonlight7", "7.0.0-dev.2", "x64",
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

  void failureAndRetry() {
    ReleaseServer server;
    QVERIFY(server.listen(QHostAddress::LocalHost));
    ReleaseNetwork network(server.serverPort());
    LauncherUpdates unconfigured(network, "", "7.0.0", "x64");
    unconfigured.check();
    QCOMPARE(unconfigured.state(), LauncherUpdates::Unconfigured);
    QVERIFY(network.requests.isEmpty());
    LauncherUpdates updates(network, "owner/Moonlight7", "7.0.0", "x64");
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
QTEST_MAIN(LauncherIntegrations)
#include "test_launcher_integrations.moc"
