#include "../launcherpreferences.h"
#include "../launcherupdates.h"
// Exercise the packaged scene and real process bridge without a network host.
#include "../clientbridge.h"
#include "../clirequest.h"
#include <QFile>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QTemporaryDir>
#include <QtTest>

class CliDiscovery : public QObject {
  Q_OBJECT
public:
  int scans = 0;
  Q_INVOKABLE void scan() {
    ++scans;
    emit candidate("192.0.2.20:47989", "Same name");
    emit candidate("192.0.2.10:47989", "Same name");
    emit finished();
  }
signals:
  void candidate(QString endpoint, QString name);
  void finished();
};

class CliArtwork : public QObject {
  Q_OBJECT
public:
  Q_INVOKABLE void reset(QString, QString) {}
  Q_INVOKABLE void setRevisions(const QVariantList &) {}
  Q_INVOKABLE QString cached(const QString &) const { return {}; }
  Q_INVOKABLE void queue(QString) {}
signals:
  void ready(QString id, QString url);
};

class CliEntryTest : public QObject {
  Q_OBJECT
  QTemporaryDir dir;

private slots:
  void initTestCase() {
    QVERIFY(dir.isValid());
    QCoreApplication::setOrganizationName("TsukiTest");
    QCoreApplication::setApplicationName("cli");
    QSettings::setDefaultFormat(QSettings::IniFormat);
    QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, dir.path());
    qputenv("REQUESTS", QFile::encodeName(dir.filePath("requests")));
    QFile fake(dir.filePath("client"));
    QVERIFY(fake.open(QIODevice::WriteOnly));
#ifndef Q_MOC_RUN
    fake.write(R"(#!/bin/sh
printf '%s %s\n' "$1" "$2" >> "$REQUESTS"
case "$1" in
ui-library-v3)
    case "$SCENARIO" in
    cert) echo 'host certificate did not match' >&2; exit 1;;
    busy*) echo 'host 61 5043 0'; echo 'meta 3 47984 1 0    '; echo '3 1 52756e6e696e67';;
    *) echo 'host 61 5043 1'; echo 'meta 0 47984 1 0    ';;
    esac
    echo '4294967295 0 47616d65'
    [ "$SCENARIO" != duplicate ] || echo '7 0 47616d65';;
stream)
    case "$SCENARIO:$3:$4" in busy*:3:--resume|*:4294967295:--launch) ;; *) exit 2;; esac
    case " $* " in *' --library-host=61 '*) ;; *) exit 2;; esac
    [ "$SCENARIO" != interrupted ] || exit 0
    echo 'live media connection started'
    if [ "$SCENARIO" = failed ]; then echo 'transport failed' >&2; exit 1; fi;;
ui-quit-session-v1)
    [ "$3" = 3 ] && [ "$4" = 61 ] || exit 2
    echo "Host confirmed quit.";;
ui-pair-v1)
    [ "$#" = 2 ] || exit 2
    echo 'Enter PIN 0037 on the verified host now' >&2
    [ "$SCENARIO" != cancel ] || exec sleep 30
    [ "$SCENARIO" != pairfail ] || { echo 'pairing proof failed' >&2; exit 1; };;
*) exit 3;;
esac
)");
#endif
    fake.close();
    QVERIFY(
        fake.setPermissions(QFileDevice::ReadOwner | QFileDevice::ExeOwner));
  }

  void syntax() {
    QVERIFY(CliRequest::parse({}).properties.isEmpty());
    auto search = CliRequest::parse({"pair", "--search"});
    QVERIFY(search.valid);
    QCOMPARE(search.properties.value("endpoint").toString(), QString());
    auto title = CliRequest::parse({"start", "192.0.2.10", "--smoke-test"});
    QVERIFY(title.valid);
    QCOMPARE(title.properties.value("selector").toString(), "--smoke-test");
    QVERIFY(!CliRequest::parse({"start", "--search"}).valid);
    QVERIFY(!CliRequest::parse({"pair", "--unknown"}).valid);
  }

  void service() {
    const QString identity(64, '6');
    const QString endpoint = "127.0.0.1:48089";
    auto service = CliRequest::parse({"--amaterasu-service", "48089", identity, "99"});
    QVERIFY(service.valid);
    if (!acceptsLaunchRows) {
      Client standalone(dir.filePath("client"));
      QVERIFY(!standalone.configureService(service.properties, "test-grant"));
      QVERIFY(!standalone.launchContext().hosted);
      return;
    }
    QVERIFY(!CliRequest::parse({"--amaterasu-service", "65536", identity, "99"}).valid);
    QVERIFY(!CliRequest::parse({"--amaterasu-service", "48089", "61", "99"}).valid);
    QVERIFY(!CliRequest::parse({"--amaterasu-service", "48089", identity, "1"}).valid);

    QFile fake(dir.filePath("local"));
    QVERIFY(fake.open(QIODevice::WriteOnly));
#ifndef Q_MOC_RUN
    fake.write(R"(#!/bin/sh
case "$1" in
ui-library-v3)
    [ "$AMATERASU_LAUNCH_V1" = test-grant ] || exit 1
    echo 'host 6666666666666666666666666666666666666666666666666666666666666666 5043 1'
    echo 'meta 0 47984 1 1    '
    echo 'multiseat local 0'
    echo '42 0 47616d65'
    echo '99 0 5473756b69';;
stream)
    printf '%s\n' "$@" > "$0.args"
    echo 'live media connection started'
    read -r line || echo 'ui-disconnect-and-exit';;
*) exit 3;;
esac
)");
#endif
    fake.close();
    QVERIFY(fake.setPermissions(QFileDevice::ReadOwner | QFileDevice::ExeOwner));
    QSettings().setValue("lastLibraryEndpoint", "192.0.2.99:47989");
    QSettings().setValue("library/v1/" + identity + "/direct", "42");
    Client wrong(fake.fileName());
    auto mismatch = service.properties;
    mismatch["serviceIdentity"] = QString(64, 'a');
    QVERIFY(wrong.configureService(mismatch, "test-grant"));
    QSignalSpy failed(&wrong, &Client::done);
    QVERIFY(wrong.run("ui-library-v3", endpoint, {}));
    QTRY_COMPARE(failed.size(), 1);
    QVERIFY(!failed.first().first().toBool());
    QVERIFY(wrong.libraryIdentity().isEmpty());

    Client backend(fake.fileName());
    QVERIFY(!backend.configureService(service.properties, {}));
    QVERIFY(backend.configureService(service.properties, "test-grant"));
    CliDiscovery discovery;
    CliArtwork artwork;
    QNetworkAccessManager network;
    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty("backend", &backend);
    engine.rootContext()->setContextProperty("discovery", &discovery);
    engine.rootContext()->setContextProperty("artwork", &artwork);
    auto *preferences = new LauncherPreferences(engine);
    preferences->setParent(&engine);
    auto *updates = new LauncherUpdates(network, {}, "0.1.0", "x64");
    updates->setParent(&engine);
    engine.setInitialProperties(
        {{"cliRequest", service.properties},
         {"launcherPreferences", QVariant::fromValue(preferences)},
         {"launcherUpdates", QVariant::fromValue(updates)}});
    QSignalSpy snapshots(&backend, &Client::snapshot);
    QSignalSpy connected(&backend, &Client::streamConnected);
    engine.load(QUrl("qrc:/Main.qml"));
    QCOMPARE(engine.rootObjects().size(), 1);
    auto *root = engine.rootObjects().first();
    QTRY_COMPARE(snapshots.size(), 1);
    QCOMPARE(snapshots.first().at(1).toList().size(), 1);
    QCOMPARE(root->property("route").toString(), "library");
    QCOMPARE(root->property("visibility").toInt(), int(QWindow::FullScreen));
    QCOMPARE(root->property("task").toString(), QString());
    QCOMPARE(discovery.scans, 0);
    QVERIFY(!backend.checkAddress("192.0.2.1:48089"));
    QVERIFY(!backend.run("ui-library-v3", "192.0.2.1:48089", {}));
    QVERIFY(backend.launchContext().hosted);
    QVERIFY(!backend.launchOptions().contains("always"));
    QVERIFY(!backend.setLaunchPreference(true));
    QVERIFY(!backend.run("stream", endpoint, {"42"}));
    QVERIFY(!backend.run("stream", endpoint, {"42", "--seat=isolated", "--seat=console"}));
    QVERIFY(!backend.run("sleep", endpoint, {}));
    QVERIFY(!backend.run("ui-quit-session-v1", endpoint, {"42"}));
    for (const auto &flag : {"--launch", "--resume", "--seat=console", "--seat=isolated:48189"})
      QVERIFY(!backend.run("stream", endpoint, {"42", flag}));
    for (const auto &id : {"99", "23"})
      QVERIFY(!backend.run("stream", endpoint, {id, "--seat=isolated"}));
    QVERIFY(QMetaObject::invokeMethod(root, "play", Q_ARG(QVariant, QVariant("42")),
                                      Q_ARG(QVariant, QVariant(""))));
    QTRY_COMPARE(connected.size(), 1);
    QFile args(fake.fileName() + ".args");
    QVERIFY(args.open(QIODevice::ReadOnly));
    const auto flags = args.readAll().split('\n');
    QCOMPARE(flags.mid(0, 3), QList<QByteArray>({"stream", endpoint.toUtf8(), "42"}));
    QVERIFY(flags.contains("--seat=isolated"));
    QVERIFY(flags.contains("--managed-plugins"));
    QVERIFY(flags.contains("--library-host=" + identity.toUtf8()));
    QVERIFY(!flags.contains("--resume") && !flags.contains("--launch"));
    QVERIFY(std::any_of(flags.begin(), flags.end(), [](const QByteArray &arg) {
      return arg.startsWith("--presentation=borderless,") || arg.startsWith("--presentation=fullscreen,");
    }));
    backend.disconnectLocal();
    QTRY_COMPARE(snapshots.size(), 2);
    QCOMPARE(root->property("visibility").toInt(), int(QWindow::FullScreen));
    QVERIFY(QMetaObject::invokeMethod(root, "navigate", Q_ARG(QVariant, QVariant("settings"))));
    QCOMPARE(root->property("route").toString(), "settings");
    QVERIFY(QMetaObject::invokeMethod(root, "navigate", Q_ARG(QVariant, QVariant("home"))));
    QTRY_COMPARE(snapshots.size(), 3);
    QCOMPARE(root->property("route").toString(), "library");
    QCOMPARE(QSettings().value("lastLibraryEndpoint").toString(), "192.0.2.99:47989");
  }

  void routes_data() {
    QTest::addColumn<QString>("scenario");
    QTest::addColumn<QStringList>("args");
    QTest::addColumn<QString>("result");
    QTest::addColumn<int>("code");
    QTest::addColumn<QString>("requests");
    const auto ep = "192.0.2.10:47989";
    const QString library = QString("ui-library-v3 %1\n").arg(ep);
    const QString stream = library + QString("stream %1\n").arg(ep);
    const QString pair = QString("ui-pair-v1 %1\n").arg(ep);
    QTest::newRow("start-id")
        << "ok" << QStringList{"start", ep, "4294967295"} << "" << 0 << stream;
    QTest::newRow("start-title-search")
        << "ok" << QStringList{"start", "--search", "Game"} << "" << 0
        << stream;
    QTest::newRow("preconnect-stop")
        << "interrupted" << QStringList{"start", ep, "Game"}
        << "stopped before connecting" << 1 << stream;
    QTest::newRow("failed-after-connect")
        << "failed" << QStringList{"start", ep, "Game"} << "transport failed"
        << 1 << stream;
    QTest::newRow("certificate-change")
        << "cert" << QStringList{"start", ep, "Game"}
        << "certificate did not match" << 1 << library;
    QTest::newRow("ambiguous-title")
        << "duplicate" << QStringList{"start", ep, "Game"} << "More than one"
        << 1 << library;
    QTest::newRow("missing-app") << "ok" << QStringList{"start", ep, "Missing"}
                                 << "No app matches" << 1 << library;
    QTest::newRow("resume-running") << "busy" << QStringList{"start", ep, "3"}
                                    << "" << 0 << stream;
    QTest::newRow("replacement-blocked")
        << "busy" << QStringList{"start", ep, "Game"} << "Quit it separately" << 1
        << library;
    QTest::newRow("pair-cancel") << "cancel" << QStringList{"pair", ep}
                                 << "Stopped waiting for pairing" << 1 << pair;
    QTest::newRow("pair-pin")
        << "pair" << QStringList{"pair", ep} << "profile saved" << 0 << pair;
    QTest::newRow("pair-search-failure")
        << "pairfail" << QStringList{"pair", "--search"}
        << "pairing proof failed" << 1 << pair;
    QTest::newRow("quit-confirmed") << "busy" << QStringList{"quit", "--search"}
          << "Host confirmed quit" << 0 << (library + QString("ui-quit-session-v1 %1\n").arg(ep));
    QTest::newRow("quit-declined") << "busy-decline" << QStringList{"quit", "--search"}
          << "No quit request" << 1 << library;
    QTest::newRow("quit-idle") << "ok" << QStringList{"quit", "--search"}
          << "No quit request" << 1 << library;
  }

  void routes() {
    QFETCH(QString, scenario);
    QFETCH(QStringList, args);
    QFETCH(QString, result);
    QFETCH(int, code);
    QFETCH(QString, requests);
    qputenv("SCENARIO", scenario.toUtf8());
    QFile log(dir.filePath("requests"));
    log.remove();
    QSettings().setValue("lastLibraryEndpoint", "192.0.2.99:47989");
    QSettings().setValue("library/v1/61/direct", "7");
    Client backend(dir.filePath("client"));
    CliDiscovery discovery;
    CliArtwork artwork;
    QNetworkAccessManager network;
    QQmlApplicationEngine engine;
    QSignalSpy exits(&engine, &QQmlEngine::exit);
    // The production application exits when it sees this signal. Keep the
    // test event loop alive to inspect the bridge and the exit code.
    QObject::disconnect(&engine, &QQmlEngine::exit,
                        QCoreApplication::instance(), nullptr);
    engine.rootContext()->setContextProperty("backend", &backend);
    engine.rootContext()->setContextProperty("discovery", &discovery);
    engine.rootContext()->setContextProperty("artwork", &artwork);
    auto *preferences = new LauncherPreferences(engine);
    preferences->setParent(&engine);
    auto *updates = new LauncherUpdates(network, {}, "0.1.0", "x64");
    updates->setParent(&engine);
    engine.setInitialProperties(
        {{"cliRequest", CliRequest::parse(args).properties},
         {"launcherPreferences", QVariant::fromValue(preferences)},
         {"launcherUpdates", QVariant::fromValue(updates)}});
    QSignalSpy pins(&backend, &Client::pairingPin);
    engine.load(QUrl("qrc:/Main.qml"));
    QCOMPARE(engine.rootObjects().size(), 1);
    auto *root = engine.rootObjects().first();
    auto *entry = root->findChild<QObject *>("cliEntry");
    QVERIFY(entry);
    if (args.value(1) == "--search") {
      QTRY_COMPARE(discovery.scans, 1);
      QCOMPARE(entry->property("phase").toString(), "search");
      QVERIFY(
          !log.exists()); // No speculative launch/pair/quit, even for a match.
      auto *hosts = root->findChild<QObject *>("cliHosts");
      auto *button = root->findChild<QObject *>("cliChooseHost");
      QVERIFY(hosts && button);
      // Search can contain saved entries before the two same-name candidates.
      QString label;
      int index = -1;
      for (int i = 0; i < hosts->property("count").toInt(); ++i) {
        QVERIFY(QMetaObject::invokeMethod(
            hosts, "textAt", Q_RETURN_ARG(QString, label), Q_ARG(int, i)));
        if (label.endsWith("192.0.2.10:47989")) {
          index = i;
          break;
        }
      }
      QVERIFY(index >= 0);
      QVERIFY(QMetaObject::invokeMethod(hosts, "activated", Q_ARG(int, index)));
      QVERIFY(button->property("enabled").toBool());
      QVERIFY(QMetaObject::invokeMethod(button, "clicked"));
    }
    if (args.first() == "pair") {
      auto *pairing = root->findChild<QObject *>("pairing");
      QVERIFY(pairing);
      QTRY_COMPARE(pins.size(), 1);
      QCOMPARE(pins.first().first().toString(), "0037");
      if (scenario == "cancel") {
        QCOMPARE(pairing->property("pin").toString(), "0037");
        QVERIFY(QMetaObject::invokeMethod(root->findChild<QObject *>("cancelPairing"), "clicked"));
      }
    }
    if (args.first() == "quit" && scenario.startsWith("busy")) {
      auto *quit = root->findChild<QObject *>("quitHostSession");
      QVERIFY(quit);
      QTRY_VERIFY(quit->property("opened").toBool());
      QVERIFY(log.open(QIODevice::ReadOnly));
      QVERIFY(!log.readAll().contains("ui-quit-session-v1"));
      log.close();
      QVERIFY(QMetaObject::invokeMethod(quit, scenario == "busy-decline" ? "reject" : "accept"));
    }
    if (!result.isEmpty()) {
      QTRY_COMPARE(entry->property("phase").toString(), "result");
      QVERIFY2(entry->property("result").toString().contains(result),
               qPrintable(entry->property("result").toString()));
      QVERIFY(root->property("visible").toBool());
      QVERIFY(exits.isEmpty());
      QVERIFY(QMetaObject::invokeMethod(entry, "dismiss"));
    }
    QTRY_COMPARE(exits.size(), 1);
    if (args.first() == "start" && code == 0)
      QVERIFY(!root->property("visible").toBool());
    QCOMPARE(exits.first().first().toInt(), code);
    if (requests.isEmpty())
      QVERIFY(!log.exists());
    else {
      QVERIFY(log.open(QIODevice::ReadOnly));
      QCOMPARE(QString::fromUtf8(log.readAll()), requests);
    }
  }
};

QTEST_MAIN(CliEntryTest)
#include "test_cli_entry.moc"
