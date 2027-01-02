#include "../generationupdates.h"
#include "../pluginupdates.h"
#include "../installerpreferences.h"
#include <QTemporaryDir>
#include <QtTest>

class InstallerTest : public QObject {
  Q_OBJECT
private slots:
  void installedCopyOnly() {
    QTemporaryDir dir;
    QVERIFY(dir.isValid());
    QSettings machine(dir.filePath("machine.ini"), QSettings::IniFormat);
    const auto root = dir.filePath("My Client");
    machine.setValue("InstallFolder", root + "/");
    QVERIFY(TsukiSetup::installedRoot(machine, root + "/UI").isEmpty());
    machine.setValue("SourceSHA256", "test");
    QCOMPARE(TsukiSetup::installedRoot(machine, root + "/UI"), root);
    QVERIFY(TsukiSetup::installedRoot(machine, dir.filePath("Portable/UI")).isEmpty());
  }

  void generationProfiles() {
    QTemporaryDir dir;
    QVERIFY(dir.isValid());
    QSettings machine(dir.filePath("machine.ini"), QSettings::IniFormat);
    const auto root = dir.filePath("Tsuki Portable");
    const auto image = QStringLiteral("0000000000000001/image");
    const auto ui = dir.filePath("Tsuki/v1/pre-release/" + image + "/UI");
    const auto portable = root + "/data/.generations/" + image;
    QCOMPARE(StreamingQt::portablePackage(portable), root);
    QCOMPARE(StreamingQt::portablePackage(portable + "/UI"), portable + "/UI");
    QVERIFY(!TsukiSetup::installedGeneration(machine, ui, dir.path()));
    machine.setValue("SourceSHA256", "test");
    QVERIFY(TsukiSetup::installedGeneration(machine, ui, dir.path()));
    QVERIFY(!TsukiSetup::installedGeneration(machine, portable + "/UI", dir.path()));
    QVERIFY(TsukiSetup::installedRoot(machine, ui).isEmpty());
  }
  void channel_data() {
    QTest::addColumn<QString>("initial");
    QTest::addColumn<QString>("automatic");
    QTest::addColumn<QString>("pending");
    QTest::newRow("manual") << QString("stable") << QString("Off") << QString("Pre-Release");
    QTest::newRow("automatic") << QString("pre-release") << QString("Pre-Release") << QString("Stable");
    QTest::newRow("already selected") << QString("stable") << QString("Off") << QString("Stable");
    QTest::newRow("managed") << QString() << QString("Off") << QString("Stable");
    QTest::newRow("failed") << QString("error") << QString("Off") << QString("Stable");
  }

  void channel() {
    QFETCH(QString, initial);
    QFETCH(QString, automatic);
    QFETCH(QString, pending);
    QTemporaryDir dir;
    QVERIFY(dir.isValid());
    qputenv("TSUKI_TEST_PROFILE", dir.filePath("fixture.ini").toUtf8());
    QSettings prefs(dir.filePath("fixture.ini"), QSettings::IniFormat);
    prefs.setValue("current", initial);
    prefs.setValue("Channel", automatic);
    prefs.setValue("PendingChannel", pending);
    prefs.sync();
    StreamingQt::CoreUpdates updates(QCoreApplication::applicationFilePath());
    TsukiSetup::start(updates, prefs);
    QTRY_VERIFY(updates.operation().isEmpty());
    prefs.sync();
    if (initial.isEmpty() || initial == "error") {
      QCOMPARE(prefs.value("PendingChannel").toString(), pending);
      QCOMPARE(prefs.value("current").toString(), initial);
      QCOMPARE(!updates.error().isEmpty(), initial == "error");
      return;
    }
    QVERIFY(!prefs.contains("PendingChannel"));
    QCOMPARE(prefs.value("firstTick").toString(), pending.toLower());
    QCOMPARE(prefs.value("LastChannel").toString(), pending);
    const auto next = pending == "Stable" ? QString("pre-release") : QString("stable");
    QVERIFY(updates.run("channel", next));
    QTRY_VERIFY(updates.operation().isEmpty());
    QCOMPARE(prefs.value("LastChannel").toString(), TsukiSetup::choice(next));
    QCOMPARE(prefs.value("Channel").toString(), automatic == "Off" ? automatic : TsukiSetup::choice(next));
  }
  void processTick() {
    QTemporaryDir dir;
    QVERIFY(dir.isValid());
    qputenv("TSUKI_TEST_PROFILE", dir.filePath("fixture.ini").toUtf8());
    QSettings prefs(dir.filePath("fixture.ini"), QSettings::IniFormat);
    prefs.setValue("current", "pre-release");
    prefs.sync();
    StreamingQt::CoreUpdates updates(QCoreApplication::applicationFilePath());
    int checks = 0;
    TsukiSetup::watchGenerations(updates, [&] { ++checks; });
    QSignalSpy reports(&updates, &StreamingQt::CoreUpdates::reportChanged);
    QVERIFY(updates.run("status"));
    QTRY_VERIFY(updates.operation().isEmpty());
    QCOMPARE(checks, 0);
    QVERIFY(updates.run("tick"));
    QTRY_VERIFY(updates.operation().isEmpty());
    QCOMPARE(reports.size(), 1);
    QCOMPARE(checks, 1);
    for (const QString state : {"error", "stable", "check", "off"}) {
      prefs.setValue("current", state == "stable" || state == "error" ? state : QString("pre-release"));
      prefs.setValue("mode", state == "check" || state == "off" ? state : QString("install"));
      prefs.sync();
      QVERIFY(updates.run("tick"));
      QTRY_VERIFY(updates.operation().isEmpty());
      QCOMPARE(checks, 1);
    }
  }
  void movedPortableProfile() {
    QTemporaryDir dir;
    QVERIFY(dir.isValid());
    QCoreApplication::setOrganizationName("Tsuki");
    QCoreApplication::setApplicationName("Tsuki");
    auto root = dir.filePath("First folder");
    const auto moved = dir.filePath("Second folder");
    QVERIFY(QDir().mkdir(root));
    QString data;
    QVERIFY(TsukiSetup::configurePortable(root, data));
    QVERIFY(data.isEmpty());
    QVERIFY(QFile(root + "/portable.dat").open(QFile::WriteOnly));
    QVERIFY(TsukiSetup::configurePortable(root, data));
    {
      QSettings prefs;
      QVERIFY(prefs.fileName().startsWith(data + "/"));
      prefs.setValue("launcher/v1/discover", false);
      prefs.sync();
      QCOMPARE(prefs.status(), QSettings::NoError);
    }
    QVERIFY(QDir().rename(root, moved));
    QVERIFY(TsukiSetup::configurePortable(moved, data));
    QVERIFY(QSettings().fileName().startsWith(moved + "/data/"));
    QVERIFY(!QSettings().value("launcher/v1/discover", true).toBool());

    int refreshed = 0;
    PluginUpdates plugins(QCoreApplication::applicationFilePath(), [&] { ++refreshed; });
    plugins.start();
    QTRY_COMPARE(refreshed, 1);
    QSettings prefs;
    QVERIFY(prefs.value(PluginUpdates::checkedKey).toLongLong() > 0);
    plugins.check();
    QTest::qWait(100);
    QCOMPARE(refreshed, 1);
    prefs.setValue(PluginUpdates::enabledKey, false);
    prefs.remove(PluginUpdates::checkedKey);
    prefs.sync();
    plugins.check();
    QTest::qWait(100);
    QCOMPARE(refreshed, 1);
    QVERIFY(!prefs.contains(PluginUpdates::checkedKey));
    prefs.setValue(PluginUpdates::enabledKey, true);
    prefs.sync();
    plugins.check();
    QTRY_COMPARE(refreshed, 2);
  }
};

int main(int argc, char **argv) {
  QCoreApplication app(argc, argv);
  const auto args = app.arguments();
  if (args.mid(1) == QStringList{"plugins", "auto-update"}) {
    puts(R"({"updated":1})");
    return 0;
  }
  if (args.value(1) == "modules" && args.value(2) == "updater") {
    QSettings prefs(qEnvironmentVariable("TSUKI_TEST_PROFILE"), QSettings::IniFormat);
    if (prefs.value("current") == "error") return 1;
    if (args.value(3) == "channel") prefs.setValue("current", args.value(4));
    const auto current = prefs.value("current").toString();
    if (args.value(3) == "tick" && !prefs.contains("firstTick")) prefs.setValue("firstTick", current);
    const QJsonObject reply{{"channel", current.isEmpty() ? QJsonValue(QJsonValue::Null) : QJsonValue(current)},
                            {"mode", prefs.value("mode", "install").toString()}, {"modules", QJsonArray()}};
    puts(QJsonDocument(reply).toJson(QJsonDocument::Compact).constData());
    return 0;
  }
  InstallerTest test;
  return QTest::qExec(&test, argc, argv);
}

#include "test_installer.moc"
