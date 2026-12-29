// Unix fake-process fixture for the same Qt bridge used by the Windows
// launcher.
#include <qt/artwork.h>
#include "../clientbridge.h"
#include <QFile>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QtTest>

using StreamingQt::Artwork;
using StreamingQt::LibrarySnapshot;
using StreamingQt::LauncherPlugins;

class LibraryBridgeTest : public QObject {
  Q_OBJECT
  static bool write(const QString &path, const QByteArray &bytes,
                    bool executable = false) {
    QFile f(path);
    if (!f.open(QIODevice::WriteOnly) || f.write(bytes) != bytes.size())
      return false;
    f.close();
    return !executable ||
           f.setPermissions(QFileDevice::ReadOwner | QFileDevice::ExeOwner);
  }
  static QByteArray snapshotFrame() {
    return R"({"ok":true,"code":"ok","message":"","state":{"installed":[],"available":[],"repositories":[],"providers":[{"id":"core.demo","contract":"video-render/1","name":"Demo renderer"}]}})"
           "\n";
  }
private slots:
  void initTestCase() { QStandardPaths::setTestModeEnabled(true); }
#ifdef STREAMING_NO_LAUNCH_PLUGIN
  void libraryWithoutLaunchProvider() {
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const auto exe = tmp.filePath("backend");
    QVERIFY(write(exe, R"SH(#!/bin/sh
test "$1" = ui-library-v3 && test -z "$STREAMING_LIBRARY_FEATURES" || exit 1
printf 'host 61 5043 0\nmeta 0 48084 1 0     1\n42 0 41\n'
)SH", true));
    Client client(exe);
    QSignalSpy done(&client, &Client::done);
    QVERIFY(client.run("ui-library-v3", "127.0.0.1:48089", {}));
    QVERIFY(done.wait() && done.takeFirst().first().toBool());
    QCOMPARE(client.libraryIdentity(), QString("61"));
    QVERIFY(client.launchOptions().isEmpty());
    QVERIFY(!client.setLaunchPreference(true));
  }
#else
  void isolatedQuitRequiresCurrentLibraryGeneration() {
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const auto exe = tmp.filePath("backend");
    QVERIFY(write(exe, R"SH(#!/bin/sh
case "$1" in
  ui-library-v3) cat "$0.reply";;
  ui-quit-session-v1) printf '%s\n' "$@" > "$0.args";;
  *) exit 1;;
esac
)SH", true));
    const QByteArray library = "host 61 5043 0\nmeta 42 48084 1 0     1\nmultiseat local 0 42 ";
    const QByteArray app = "\n42 1 41\n";
    const QString ep = "127.0.0.1:48089";
    const QString generation(32, 'a');
    const QStringList quit{"42", "core.multiseat", generation};
    QSettings::setDefaultFormat(QSettings::IniFormat);
    QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, tmp.path());
    Client client(exe);
    QSignalSpy done(&client, &Client::done);
    auto run = [&](const QString &cmd, const QStringList &args = {}) {
      return client.run(cmd, ep, args) && done.wait() && done.takeFirst().first().toBool();
    };
    QVERIFY(write(exe + ".reply", library + generation.toLatin1() + app));
    QVERIFY(run("ui-library-v3"));
    QVERIFY(!client.run("ui-quit-session-v1", ep, {"43", "core.multiseat", generation}));
    QVERIFY(!client.run("ui-quit-session-v1", ep, {"42", "core.other", generation}));
    QVERIFY(!client.run("ui-quit-session-v1", "127.0.0.1:48090", quit));
    QVERIFY(run("ui-quit-session-v1", quit));
    QFile args(exe + ".args");
    QVERIFY(args.open(QIODevice::ReadOnly));
    QCOMPARE(args.readAll(), "ui-quit-session-v1\n127.0.0.1:48089\n42\ncore.multiseat\n" +
                                 generation.toLatin1() + "\n61\n");
    args.close();
    QVERIFY(write(exe + ".reply", library + QByteArray(32, 'b') + app));
    QVERIFY(run("refresh-library"));
    QVERIFY(!client.run("ui-quit-session-v1", ep, quit));
    // The console's independent action must still address the same app.
    QVERIFY(run("ui-quit-session-v1", {"42"}));
    QVERIFY(args.open(QIODevice::ReadOnly));
    QCOMPARE(args.readAll(), QByteArray("ui-quit-session-v1\n127.0.0.1:48089\n42\n61\n"));
  }
  void concurrentSeatViewers() {
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const QString exe = tmp.filePath("backend");
    QCoreApplication::setOrganizationName("TsukiTest");
    QSettings::setDefaultFormat(QSettings::IniFormat);
    QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, tmp.path());
    QCoreApplication::setApplicationName("seat-test-" + QUuid::createUuid().toString());
    QVERIFY(write(exe, R"SH(#!/bin/sh
case "$1" in
  ui-library-v3)
    test "$STREAMING_LIBRARY_FEATURES" = 1 || exit 4
    cat "$0.reply";;
  stream)
    case "$4" in
      --seat=isolated:48189) role=isolated;;
      --resume) role=console;;
      *) exit 3;;
    esac
    printf '%s\n' "$@" > "$0.$role"
    echo "live media connection started"
    read -r _ || exit 0;;
  *) exit 1;;
esac
)SH", true));
    const QByteArray library = "host 61 5043 0\nmeta 42 48084 1 0     1\n";
    const QByteArray app = "run " + QByteArray(64, 'a') + "\n42 1 41\n";
    QVERIFY(write(exe + ".reply", library + "multiseat ready 48189\n" + app));
    LibrarySnapshot invalid;
    QVERIFY(!LibrarySnapshot::parse(library + "multiseat ready 0\n" + app, invalid));
    QVERIFY(!LibrarySnapshot::parse(library + "multiseat ready https://invalid\n" + app, invalid));
    const QString ep = "127.0.0.1:48089";
    Client a(exe), b(exe);
    QSignalSpy left(&a, &Client::done), right(&b, &Client::done);
    QSignalSpy playingA(&a, &Client::streamConnected), playingB(&b, &Client::streamConnected);
    QVERIFY(a.run("ui-library-v3", ep, {}));
    QVERIFY(left.wait() && left.takeFirst().first().toBool());
    QCOMPARE(a.launchOptions()["state"].toString(), QString("ready"));
    QVERIFY(!a.launchOptions()["always"].toBool());
    QVERIFY(a.setLaunchPreference(true));
    QVERIFY(a.run("stream", ep, {"42", "--seat=isolated:48189"}));
    QVERIFY(playingA.wait());
    QVERIFY(b.run("ui-library-v3", ep, {}));
    QVERIFY(right.wait() && right.takeFirst().first().toBool());
    QVERIFY(b.launchOptions()["viewingElsewhere"].toBool());
    QVERIFY(b.launchOptions()["always"].toBool());
    QVERIFY(b.run("stream", ep, {"42", "--resume", "--seat=console"}));
    QVERIFY(playingB.wait());
    QFile child(exe + ".isolated"), console(exe + ".console");
    QVERIFY(child.open(QIODevice::ReadOnly) && console.open(QIODevice::ReadOnly));
    QVERIFY(!child.readAll().contains("--invocation="));
    QVERIFY(console.readAll().contains("--invocation="));
    b.disconnectLocal();
    QVERIFY(right.wait());
    QVERIFY(left.isEmpty());
    a.disconnectLocal();
    QVERIFY(left.wait());
    QVERIFY(!b.launchOptions()["viewingElsewhere"].toBool());
    QVERIFY(write(exe + ".reply", library + app));
    QVERIFY(b.run("refresh-library", ep, {}));
    QVERIFY(right.wait());
    QVERIFY(b.launchOptions()["state"].toString().isEmpty());
    QVERIFY(b.launchOptions()["always"].toBool());
    QVERIFY(!b.run("stream", ep, {"42", "--seat=isolated:48189"}));
    QVERIFY(b.setLaunchPreference(false));
  }
#endif
  void providerLibraryAndOpaqueHandles() {
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const auto exe = tmp.filePath("backend");
    QVERIFY(QDir(tmp.path()).mkdir("core-plugins"));
    for (auto role : {"host-provider", "session-provider"})
      QVERIFY(write(tmp.filePath(QString("core-plugins/%1.json").arg(role)), "{}"));
    const QByteArray data = R"({"identity":"room-server","name":"Room","apps":[{"id":"painting/demo","name":"Paint","running":false}],"idle":true})";
    QVERIFY(write(exe + ".reply", data));
    QVERIFY(write(exe, R"SH(#!/bin/sh
case "$1" in
  ui-library-v3) cat "$0.reply";;
  stream) printf '%s\n' "$@" > "$0.args"; echo "live media connection started";;
  *) exit 1;;
esac
)SH", true));
    Client c(exe);
    QVERIFY(c.validEndpoint("example:room"));
    QVERIFY(!c.validEndpoint("local:demo"));
    QVERIFY(!c.validEndpoint("../parent"));
    QSignalSpy done(&c, &Client::done);
    QVERIFY(c.run("ui-library-v3", "example:room", {}));
    QVERIFY(done.wait());
    QVERIFY(done.takeFirst().first().toBool());
    QCOMPARE(c.libraryIdentity(), QString("726f6f6d2d736572766572"));
    QVERIFY(c.run("stream", "example:room", {"painting/demo"}));
    QVERIFY(done.wait());
    QVERIFY(done.takeFirst().first().toBool());
    QFile args(exe + ".args");
    QVERIFY(args.open(QIODevice::ReadOnly));
    QVERIFY(args.readAll().contains("example:room\npainting/demo\n--library-host=726f6f6d2d736572766572\n"));
    LibrarySnapshot snap;
    QVERIFY(!LibrarySnapshot::fromProvider(
        R"({"identity":"room","name":"Room","idle":true,"apps":[{"id":"a","name":"A","running":false},{"id":"a","name":"B","running":false}]})", snap));
    c.forgetPc("example:room");
  }
  void providerPlayback() {
    const auto backend = qEnvironmentVariable("STREAMING_TEST_STREAM_BACKEND");
    if (backend.isEmpty())
      QSKIP("Run sdk/runtime/tests/test-stream-providers.py with STREAMING_TEST_STREAM_BRIDGE");
    Client client(backend);
    const QString address = "example:room";
    QSignalSpy done(&client, &Client::done), snapshot(&client, &Client::snapshot),
        connected(&client, &Client::streamConnected);
    QVERIFY(client.validEndpoint(address));
    QVERIFY(client.run("pair", address, {}));
    QVERIFY(done.wait());
    QVERIFY(done.takeFirst().first().toBool());
    QVERIFY(client.run("ui-library-v3", address, {}));
    QVERIFY(done.wait());
    QVERIFY(done.takeFirst().first().toBool());
    QCOMPARE(snapshot.size(), 1);
    const auto games = snapshot.first().at(1).toList();
    QCOMPARE(games.size(), 1);
    const auto id = games.first().toMap().value("appid").toString();
    QCOMPARE(id, QString("painting/demo"));
    QVERIFY(client.runWithFields("stream", address,
                                 {id, "--channels=300", "--bitrate=7000000000"},
                                 {{"room", 17}}));
    QVERIFY(done.wait(15000));
    QVERIFY(done.takeFirst().first().toBool());
    QCOMPARE(connected.size(), 1);
  }
  void streamLogSurvivesFailure() {
    QTemporaryDir tmp;
    QCoreApplication::setApplicationName("log-test-" + QUuid::createUuid().toString());
    QDir logs(QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation) + "/logs");
    const auto exe = tmp.filePath("backend");
    QVERIFY(write(exe, R"SH(#!/bin/sh
case "$1" in
ui-library-v3) printf 'host 61 5043 1\nmeta 0 47984 1 0    \n3 0 41\n';;
ui-pair-v1) echo private-pairing-marker >&2;;
stream) echo ui-stage streaming; printf 'decoder error' >&2; read -r _; exit 7;;
esac
)SH", true));
    Client client(exe);
    QSignalSpy done(&client, &Client::done), stage(&client, &Client::stageChanged);
    QVERIFY(client.run("pair", "a", {}));
    QVERIFY(done.wait());
    QVERIFY(client.run("ui-library-v3", "a", {}));
    QVERIFY(done.wait());
    QVERIFY(!logs.exists());
    QVERIFY(client.run("stream", "a", {"3"}));
    QVERIFY(stage.wait());
    QCOMPARE(logs.entryList({"*.log"}).size(), 1);
    QFile log(logs.filePath(logs.entryList({"*.log"}).first()));
    QVERIFY(log.open(QIODevice::ReadOnly));
    QVERIFY(log.readAll().contains("stdout: ui-stage streaming"));
    client.disconnectLocal();
    QVERIFY(done.wait());
    QVERIFY(log.seek(0));
    const auto contents = log.readAll();
    QVERIFY(contents.contains("stderr: decoder error"));
    QVERIFY(contents.contains("normal exit, code=7"));
    QVERIFY(!contents.contains("private-pairing-marker"));
    log.close();
    QVERIFY(logs.removeRecursively());
  }
  void artworkSurvivesRestartAndIsScopedToHost() {
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const auto exe = tmp.filePath("backend"), cache = tmp.filePath("cache");
    QImage image(24, 36, QImage::Format_RGB32);
    image.fill(Qt::magenta);
    QVERIFY(image.save(exe + ".png"));
    QVERIFY(write(exe, R"SH(#!/bin/sh
[ "$1:$3:$4" = ui-cover-v2:42:61 ] || exit 1
printf 'fetch\n' >> "$0.calls"
cat "$0.png"
)SH", true));
    QString url;
    {
      Artwork art(exe, cache);
      QSignalSpy ready(&art, &Artwork::ready);
      art.reset("192.0.2.1", "61");
      QVERIFY(art.cached("42").isEmpty());
      art.queue("42");
      art.queue("42");
      QVERIFY(ready.wait());
      url = ready.first().at(1).toString();
      QCOMPARE(art.cached("42"), url);
    }
    Artwork reopened(exe, cache);
    reopened.reset("192.0.2.2", "61");
    QCOMPARE(reopened.cached("42"), url);
    reopened.queue("42");
    QFile calls(exe + ".calls");
    QVERIFY(calls.open(QIODevice::ReadOnly));
    QCOMPARE(calls.readAll(), "fetch\n");
    reopened.reset("192.0.2.1", "62");
    QVERIFY(reopened.cached("42").isEmpty());
    reopened.reset("192.0.2.1", "61");
    QVERIFY(reopened.cached("../42").isEmpty());
    QVERIFY(write(QUrl(url).toLocalFile(), "corrupt thumbnail"));
    QVERIFY(reopened.cached("42").isEmpty());
    QSignalSpy ready(&reopened, &Artwork::ready);
    reopened.queue("42");
    QVERIFY(ready.wait());
    QCOMPARE(reopened.cached("42"), url);
  }
  void artworkRevisionDropsSupersededFetches() {
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const auto exe = tmp.filePath("backend"), cache = tmp.filePath("cache");
    QImage image(24, 36, QImage::Format_RGB32);
    image.fill(Qt::blue);
    QVERIFY(image.save(exe + ".png"));
    QVERIFY(write(exe, "#!/bin/sh\nprintf x >> \"$0.calls\"\ncat \"$0.png\"\n", true));
    Artwork art(exe, cache);
    QSignalSpy ready(&art, &Artwork::ready);
    auto revision = [&](QString token) {
      art.setRevisions({QVariantMap{{"appid", "42"}, {"artworkRevision", token}}});
    };
    art.reset("192.0.2.1", "61");
    QVariantList initial;
    for (int i = 1; i <= 64; ++i)
      initial.append(QVariantMap{{"appid", QString::number(i)}, {"artworkRevision", "old"}});
    art.setRevisions(initial);
    art.queue("42");
    // Reserve all 64 slots, then retire the other queued games on refresh.
    for (int i = 1; i <= 64; ++i) art.queue(QString::number(i));
    // The started process still owns its slot. Only the new revision may publish.
    revision("../new");
    art.queue("42");
    art.queue("42");
    QVERIFY(ready.wait());
    const auto url = ready.first().at(1).toString();
    QVERIFY(!QUrl(url).fileName().contains("new"));
    QCOMPARE(art.cached("42"), url);
    QFile calls(exe + ".calls");
    QVERIFY(calls.open(QIODevice::ReadOnly));
    QCOMPARE(calls.readAll(), "xx");
    revision("old");
    QVERIFY(art.cached("42").isEmpty());
    art.reset("192.0.2.2", "61");
    QVERIFY(art.cached("42").isEmpty());
    revision("../new");
    QCOMPARE(art.cached("42"), url);
  }
  void refreshKeepsIdentityAndUpdatesQuitTarget() {
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const auto exe = tmp.filePath("backend");
    QVERIFY(write(exe, R"SH(#!/bin/sh
case "$1" in
ui-library-v3)
  id=61; [ ! -e "$0.changed" ] || id=62
  if [ -e "$0.playing" ]; then running=1; idle=0; app=42
  else running=0; idle=1; app=0; fi
  printf 'host %s 5043 %s\nmeta %s 47984 1 0    \n42 %s 41\n' "$id" "$idle" "$app" "$running";;
stream) touch "$0.playing"; echo 'live media connection started';;
ui-quit-session-v1) [ "$3:$4" = 42:61 ] && rm "$0.playing";;
*) exit 1;;
esac
)SH", true));
    Client client(exe);
    QSignalSpy done(&client, &Client::done), snapshots(&client, &Client::snapshot);
    const QString ep = "192.0.2.1";
    auto run = [&](const QString &cmd, QStringList args = {}) {
      done.clear();
      return client.run(cmd, ep, args) && done.wait() && done.first().first().toBool();
    };
    auto running = [&] { return snapshots.last().at(1).toList().first().toMap().value("running").toBool(); };
    QVERIFY(run("ui-library-v3"));
    QVERIFY(!running());
    QVERIFY(run("stream", {"42"}));
    QVERIFY(!client.run("ui-quit-session-v1", ep, {"42"}));
    QVERIFY(run("refresh-library"));
    QVERIFY(running());
    QVERIFY(!client.run("refresh-library", "192.0.2.2", {}));
    QVERIFY(write(exe + ".changed", {}));
    QVERIFY(!run("refresh-library"));
    QCOMPARE(snapshots.size(), 2);
    QCOMPARE(client.libraryIdentity(), "61");
    QVERIFY(QFile::remove(exe + ".changed"));
    QVERIFY(run("ui-quit-session-v1", {"42"}));
    QVERIFY(run("refresh-library"));
    QVERIFY(!running());
  }
  void packageFieldsAndOperationsFollowTheSelectedLibrary() {
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const auto exe = tmp.filePath("backend");
    const QByteArray fields = QByteArray(R"({"fields":{"Hint":["one","two"]}})").toHex();
    QByteArray script = R"SH(#!/bin/sh
case "$1" in
ui-library-v3)
  printf 'host 61 5043 0\nmeta 42 47984 1 0    \nfields FIELDS\nrun STAMP\n42 1 41\n';;
ui-operation-v1)
  [ "$3" = 61 ] && [ "$(cat)" = '{"operation":"sample"}' ] || exit 2
  echo '{"status":409,"etag":"v9"}';;
stream)
  printf '%s' "$4" > "$0.args"
  echo 'ui-fields FIELDS'
  echo 'live media connection started';;
*) exit 1;;
esac
)SH";
    script.replace("FIELDS", fields).replace("STAMP", QByteArray(64, 'a'));
    QVERIFY(write(exe, script, true));
    Client client(exe);
    const QString ep = "192.0.2.1";
    QSignalSpy done(&client, &Client::done), reply(&client, &Client::operationReply);
    QSignalSpy started(&client, &Client::startFields);
    const QVariantMap call{{"operation", "sample"}};
    QVERIFY(!client.peerOperation(ep, call));
    QVERIFY(client.run("ui-library-v3", ep, {}));
    QVERIFY(done.wait() && done.takeFirst().first().toBool());
    QCOMPARE(client.serverFields()["Hint"].toStringList(), QStringList({"one","two"}));
    QVERIFY(!client.peerOperation("192.0.2.2", call));
    QVERIFY(client.peerOperation(ep, call));
    QVERIFY(done.wait() && done.takeFirst().first().toBool());
    QCOMPARE(reply.takeFirst().first().toMap()["status"].toInt(), 409);
    QVERIFY(!client.runWithFields("stream", ep, {"42"}, {{"run","untrusted"}}));
    QVERIFY(client.runWithFields("stream", ep, {"42"}, {{"values",QVariantMap{{"Mode","m1"}}}}));
    QVERIFY(done.wait() && done.takeFirst().first().toBool());
    QCOMPARE(started.takeFirst().first().toMap(), client.serverFields());
    QFile args(exe + ".args");
    QVERIFY(args.open(QIODevice::ReadOnly));
    const auto invocation = QJsonDocument::fromJson(QByteArray::fromHex(args.readAll().mid(13))).object();
    QCOMPARE(invocation["run"].toString(), QString(64, 'a'));
    QCOMPARE(invocation["values"].toObject()["Mode"].toString(), "m1");
  }
  void extendedServerFieldsAreSeparateFromAppMetadata() {
    const auto data = QByteArray(R"({"fields":{"Entry":["a","b","c","d","e","f","g","h","i"]},"overflow":["Other"]})").toHex();
    LibrarySnapshot snap;
    QVERIFY(LibrarySnapshot::parse("host 61 5043 0\nmeta 3 47984 1 0    \nfields " + data + "\n3 1 41\n", snap));
    QCOMPARE(snap.overflow, QStringList({"Other"}));
    QCOMPARE(snap.providerFields["Entry"].toStringList().size(), 9);
    QVariantMap app;
    QVERIFY(!LibrarySnapshot::metadata(data, app));
  }
  void pairedSessionControlIsExplicit() {
    LibrarySnapshot snap;
    QVERIFY(LibrarySnapshot::parse("host 61 5043 0\nmeta 3 47984 1 0     1\n3 1 41\n", snap));
    QVERIFY(snap.info.value("pairedSessionControl").toBool());
    QVERIFY(LibrarySnapshot::parse("host 61 5043 0\nmeta 3 47984 1 0    \n3 1 41\n", snap));
    QVERIFY(!snap.info.value("pairedSessionControl").toBool());
  }
  void snapshotIsAtomic() {
    LibrarySnapshot snap;
    QVERIFY(LibrarySnapshot::parse(
        "host 61 5043 1\r\nmeta 0 47984 1 0    \r\n4294967295 0 47616d65\r\n",
        snap));
    QCOMPARE(snap.games.first().toMap()["appid"].toString(), "4294967295");
    QVERIFY(!LibrarySnapshot::parse(
        "host 62 5043 0\nmeta 3 47984 1 0    \n4 0 41\n4 0 42\n", snap));
    QCOMPARE(snap.identity, "61");
    QVERIFY(!LibrarySnapshot::parse(
        "host 61 5043 1\nmeta 0 47984 1 0    \n4294967296 0 41\n", snap));
  }
  void libraryMetadataIsBoundedAndSeparate() {
    LibrarySnapshot snap;
    const QByteArray prefix("host 61 5043 1\nmeta 0 47984 1 0    \n42 0 41 ");
    auto parse = [&](QByteArray json) {
      return LibrarySnapshot::parse(prefix + json.toHex() + '\n', snap);
    };
    QVERIFY(parse(R"({"fields":{"Source":["one","two"],"appid":["7"]},"artworkRevision":"v1"})"));
    auto game = snap.games.first().toMap();
    QCOMPARE(game["appid"].toString(), "42");
    const auto fields = game["fields"].toMap();
    QCOMPARE(fields["Source"].toStringList(), QStringList({"one", "two"}));
    QCOMPARE(fields["appid"].toStringList(), QStringList({"7"}));
    QCOMPARE(game["artworkRevision"].toString(), "v1");
    QVERIFY(!parse(R"({"appid":"7"})"));
    QVERIFY(!parse(R"({"fields":{"1bad":["label"]}})"));
    QVERIFY(!parse(R"({"fields":{"Source":["\u202e"]}})"));
    QVERIFY(!parse(R"({"fields":{"Source":["one",2]}})"));
    QVERIFY(!parse(R"({"fields":{"Source":[]}})"));
    QVERIFY(!parse(R"({"fields":{"Source":["a","b","c","d","e","f","g","h","i"]}})"));
    QVERIFY(!parse(R"({"artworkRevision":"   "})"));
    QVERIFY(!parse("{\"artworkRevision\":\"" + QByteArray(257, 'a') + "\"}"));
    // Room for 16 protocol plugins, and nothing beyond.
    auto sized = [](qsizetype size) {
      const QByteArray json(R"({"fields":{"Source":["wide"]}})");
      return QByteArray(size - json.size(), ' ') + json;
    };
    auto counted = [](qsizetype count) {
      QJsonObject fields;
      for (qsizetype i = 0; i < count; ++i) fields[QString("f%1").arg(i)] = QJsonArray{"x"};
      return QJsonDocument(QJsonObject{{"fields", fields}}).toJson(QJsonDocument::Compact);
    };
    QVERIFY(!parse(sized(LibrarySnapshot::MaxText + 1)));
    QVERIFY(!parse(counted(LibrarySnapshot::MaxFields + 1)));
    QVERIFY(!LibrarySnapshot::parse(prefix + "7B7D\n", snap));
    QCOMPARE(snap.games.first().toMap(), game);
    QVERIFY(parse(sized(LibrarySnapshot::MaxText)));
    QVERIFY(parse(counted(LibrarySnapshot::MaxFields)));
    QCOMPARE(snap.games.first().toMap()["fields"].toMap().size(), LibrarySnapshot::MaxFields);
    QVERIFY(parse(R"({"artworkRevision":"v2"})"));
    QVERIFY(!snap.games.first().toMap().contains("fields"));
    QVERIFY(parse(R"({"fields":{"Source":["only"]}})"));
    QVERIFY(!snap.games.first().toMap().contains("artworkRevision"));
  }
  void streamDefaultsAndHostOverrides() {
    QTemporaryDir dir;
    QVERIFY(dir.isValid());
    QCoreApplication::setOrganizationName("TsukiTest");
    QCoreApplication::setApplicationName("defaults");
    QSettings::setDefaultFormat(QSettings::IniFormat);
    QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, dir.path());
    const QString pc = "192.0.2.1", other = "192.0.2.1:47990";
    const QVariantMap local{{"width", 1920}}, custom{{"width", 3840}};
    Client writer;
    writer.saveVideo(pc, custom);
    writer.saveVideo({}, local);
    writer.saveVrr({}, "1,500,9900,60,500,1");
    writer.savePreference({}, "grayscale", true);
    writer.savePreference(pc, "grayscale", false);
    writer.saveVideo("local:demo", custom);
    Client reader;
    QCOMPARE(reader.videoProfile({}), local);
    QCOMPARE(reader.videoProfile(other), local);
    QCOMPARE(reader.videoProfile(pc + ":47989"), custom);
    QCOMPARE(reader.vrr(other), QString("1,500,9900,60,500,1"));
    QVERIFY(reader.preference(other, "grayscale"));
    QVERIFY(!reader.preference(pc, "grayscale"));
    QVERIFY(!reader.validEndpoint({}));
    QVERIFY(!reader.validEndpoint("local:demo"));
    QVERIFY(reader.videoProfile("local:demo").isEmpty());
    QVERIFY(reader.savedPcs().isEmpty());
  }
  void pluginSnapshotsAreAtomic() {
    QTemporaryDir dir;
    QVERIFY(dir.isValid());
    const auto exe = dir.filePath("backend"), reply = exe + ".reply";
    QVERIFY(write(exe, R"SH(#!/bin/sh
[ "$1:$2" = plugins:manage ] || exit 1
printf '%s\n' "$@" > "$0.args"
cat "$0.reply"
[ ! -e "$0.fail" ]
)SH",
                  true));
    LauncherPlugins plugins(exe);
    QVERIFY(!plugins.loaded());
    QVERIFY(write(reply, snapshotFrame()));
    plugins.run("state");
    QTRY_VERIFY(!plugins.busy());
    QVERIFY2(plugins.ok(), qPrintable(plugins.message()));
    QVERIFY(plugins.loaded());
    const auto providers = plugins.providers();
    QCOMPARE(providers.size(), 1);
    QCOMPARE(providers.first().toMap()["id"], "core.demo");
    // In each case the manager keeps its last *entire* accepted snapshot.
    const auto good = snapshotFrame();
    for (const auto &invalid : QList<QByteArray>{
             "{garbage}\n", good.trimmed(), good + good,
             good + "data after terminal\n",
             QByteArray(good).replace("\"available\":[]", "\"available\":{}"),
             QByteArray(good).replace("\"installed\":[]", "\"installed\":[{}]"),
             QByteArray(good).replace("\"providers\":[{",
                                      "\"providers\":[{}, {"),
             R"({"phase":"installing","percent":101})"
             "\n" +
                 good,
             R"({"phase":"invented"})"
             "\n" +
                 good,
             QByteArray(R"({"phase":"saving"})"
                        "\n")
                     .repeated(33) +
                 good,
             QByteArray(good).replace("\"code\":\"ok\"",
                                      "\"code\":\"failure\""),
             QByteArray(4 * 1024 * 1024, ' ') + good}) {
      QVERIFY(write(reply, invalid));
      plugins.run("state");
      QTRY_VERIFY(!plugins.busy());
      QVERIFY(!plugins.ok());
      QCOMPARE(plugins.code(), "invalid_response");
      QCOMPARE(plugins.providers(), providers);
      QVERIFY(plugins.loaded());
    }
    QVERIFY(write(reply, good));
    QVERIFY(write(exe + ".fail", {}));
    plugins.run("state");
    QTRY_VERIFY(!plugins.busy());
    QVERIFY(!plugins.ok());
    QCOMPARE(plugins.providers(), providers);
    QVERIFY(QFile::remove(exe + ".fail"));
    QVERIFY(
        write(reply,
              R"({"ok":false,"code":"conflict","message":"Choose one filter."})"
              "\n"));
    plugins.run("install", {"streaming:collection", "example.tone"});
    QTRY_VERIFY(!plugins.busy());
    QVERIFY(!plugins.ok());
    QCOMPARE(plugins.action(), "install");
    QCOMPARE(plugins.target(), "example.tone");
    QCOMPARE(plugins.code(), "conflict");
    QCOMPARE(plugins.message(), "Choose one filter.");
    QCOMPARE(plugins.providers(), providers);
    plugins.run("configure", {"example.tone", QVariantMap{{"strength", 42}}});
    QTRY_VERIFY(!plugins.busy());
    QFile args(exe + ".args");
    QVERIFY(args.open(QIODevice::ReadOnly));
    QCOMPARE(args.readAll(),
             "plugins\nmanage\nconfigure\nexample.tone\n{\"strength\":42}\n");
    plugins.run("configure", {"example.tone", "[]"});
    QVERIFY(!plugins.busy());
    QCOMPARE(plugins.code(), "invalid_arguments");
    plugins.run("unexpected");
    QVERIFY(!plugins.busy());
    QCOMPARE(plugins.code(), "invalid_arguments");
    plugins.run("choose", {"input.key.Left Shift", "core.a"});
    QTRY_VERIFY(!plugins.busy());
    args.close();
    QVERIFY(args.open(QIODevice::ReadOnly));
    QCOMPARE(args.readAll(), "plugins\nmanage\nchoose\ninput.key.Left Shift\ncore.a\n");
    plugins.run("choose", {"picture.view", "../a"});
    QVERIFY(!plugins.busy());
    QCOMPARE(plugins.code(), "invalid_arguments");
    // A choice may only name providers of the same snapshot, once each.
    const auto asked = [&](const QByteArray &choices) {
      return QByteArray(good).replace("\"available\":[]", "\"available\":[],\"choices\":" + choices);
    };
    const auto question = [](const QByteArray &options, const QByteArray &active = "[]") {
      return R"({"claim":"picture.view","title":"View","needed":true,"active":)" + active + ",\"options\":" + options + "}";
    };
    const QByteArray demo = R"({"id":"core.demo","runs":["core.demo"]})";
    const auto fine = question("[" + demo + "]", R"(["core.demo"])");
    for (const auto &choices : QList<QByteArray>{"{}", "[7]", "[" + question("[]") + "]", "[" + fine + "," + fine + "]",
         "[" + question("[" + demo + "," + demo + "]") + "]", "[" + question("[" + demo + "]", R"(["core.other"])") + "]",
         "[" + question(R"([{"id":"core.other","runs":[]}])") + "]", "[" + question(R"([{"id":"core.demo","runs":["core.other"]}])") + "]"}) {
      QVERIFY(write(reply, asked(choices)));
      plugins.run("state");
      QTRY_VERIFY(!plugins.busy());
      QCOMPARE(plugins.code(), "invalid_response");
      QVERIFY(plugins.choices().isEmpty());
    }
    QVERIFY(write(reply, asked("[" + fine + "]")));
    plugins.run("state");
    QTRY_VERIFY(!plugins.busy());
    QCOMPARE(plugins.choices().size(), 1);
    // A killed writer could have committed and lost the reply. Reload from
    // disk rather than retrying a write based on the stale last snapshot.
    QVERIFY(write(reply, "truncated"));
    plugins.run("disable", {"example.one"});
    QTRY_VERIFY(!plugins.busy());
    QCOMPARE(plugins.code(), "invalid_response");
    QCOMPARE(plugins.providers(), providers);
    plugins.run("disable", {"example.one"});
    QVERIFY(!plugins.busy());
    QCOMPARE(plugins.code(), "reload_required");
    QVERIFY(write(reply, good));
    plugins.run("state");
    QTRY_VERIFY(!plugins.busy());
    QVERIFY(plugins.ok());
    plugins.run("disable", {"example.one"});
    QTRY_VERIFY(!plugins.busy());
    QVERIFY(plugins.ok());
  }
  void pluginChannelAndZipArguments() {
    QTemporaryDir dir;
    QVERIFY(dir.isValid());
    const auto exe = dir.filePath("backend");
    QVERIFY(write(exe, R"SH(#!/bin/sh
printf '%s\n' "$@" > "$0.args"
cat "$0.reply"
)SH", true));
    QVERIFY(write(exe + ".reply", snapshotFrame()));
    LauncherPlugins manager(exe);
    const QString id = "studio.test", pin(64, 'a');
    const auto path = dir.filePath("Test package.ZIP");
    const auto url = QUrl::fromLocalFile(path).toString(QUrl::FullyEncoded);
    auto call = [&](const QString &action, const QVariantList &args, const QStringList &forwarded) {
      manager.run(action, args);
      QTRY_VERIFY(!manager.busy());
      QVERIFY2(manager.ok(), qPrintable(manager.message()));
      QFile log(exe + ".args");
      QVERIFY(log.open(QIODevice::ReadOnly));
      const auto expected = QStringList{"plugins", "manage", action} + forwarded;
      QCOMPARE(log.readAll(), expected.join('\n').toUtf8() + '\n');
    };
    for (const QString &channel : QStringList{"stable", "pre-release"})
      call("channel", {id, "streaming:collection", channel}, {id, "streaming:collection", channel});
    for (const QString &selector : QStringList{"zip", "zip-prerelease"}) {
      call("install-release", {url, selector, pin, id}, {path, selector, pin, id});
      for (const auto &invalid : QStringList{"file://remote/data.zip", "file:///bad%00path.zip", "file:///other.txt"}) {
        manager.run("preview", {invalid, selector});
        QCOMPARE(manager.code(), QString("invalid_arguments"));
      }
    }
    manager.run("channel", {id, "streaming:collection", "zip-prerelease"});
    QCOMPARE(manager.code(), QString("invalid_arguments"));
  }
  void pluginProgressAndCancellation() {
    QTemporaryDir dir;
    QVERIFY(dir.isValid());
    const auto exe = dir.filePath("backend");
    QVERIFY(write(exe, R"SH(#!/bin/sh
case "$3" in
preview) printf '{"phase":"downloading"}\n'; exec sleep 20;;
install) printf '{"phase":"verifying","percent":50}\n'; while [ ! -f "$0.go" ]; do sleep 0.02; done;;
esac
cat "$0.reply"
)SH",
                  true));
    QVERIFY(write(exe + ".reply", snapshotFrame()));
    LauncherPlugins plugins(exe);
    plugins.run("preview", {"https://example.test"});
    QTRY_COMPARE(plugins.phase(), "downloading");
    QCOMPARE(plugins.percent(), -1);
    plugins.cancel();
    plugins.run("state"); // ignored until child exit
    QTRY_VERIFY(!plugins.busy());
    QCOMPARE(plugins.action(), "preview");
    QCOMPARE(plugins.code(), "cancelled");
    QVERIFY(!plugins.ok());
    QVERIFY(plugins.preview().isEmpty());
    plugins.run("install", {"streaming:collection", "example.one"});
    QTRY_COMPARE(plugins.phase(), "verifying");
    QCOMPARE(plugins.percent(), 50);
    plugins.cancel();
    QVERIFY(plugins.busy());
    QVERIFY(write(exe + ".go", {}));
    QTRY_VERIFY(!plugins.busy());
    QVERIFY2(plugins.ok(), qPrintable(plugins.message()));
    QVERIFY(plugins.loaded());
    LauncherPlugins timed(exe, 300);
    timed.run("preview", {"https://example.test"});
    QTRY_VERIFY(!timed.busy());
    QCOMPARE(timed.code(), "timeout");
    timed.run("state");
    QTRY_VERIFY(!timed.busy());
    QVERIFY(timed.ok());
    LauncherPlugins missing(dir.filePath("missing"));
    missing.run("state");
    QTRY_VERIFY(!missing.busy());
    QCOMPARE(missing.code(), "backend_unavailable");
  }
  void pluginStreamReport() {
    QTemporaryDir dir;
    QVERIFY(dir.isValid());
    QCoreApplication::setOrganizationName("TsukiTest");
    QCoreApplication::setApplicationName("plugins");
    QSettings::setDefaultFormat(QSettings::IniFormat);
    QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, dir.path());
    const auto exe = dir.filePath("backend");
    QVERIFY(write(exe, R"SH(#!/bin/sh
case "$1" in
ui-library-v3) printf 'host 61 5043 1\nmeta 0 47984 1 0    \n3 0 41\n';;
stream) printf '%s\n' "$@" > "$0.args"; cat "$0.report"
        printf 'ui-stage Preconnection\n'; read -r _ || exit 0;;
esac
)SH",
                  true));
    Client client(exe);
    QSignalSpy done(&client, &Client::done),
        stage(&client, &Client::stageChanged);
    QVERIFY(client.run("ui-library-v3", "192.0.2.1", {}));
    QVERIFY(done.wait());
    QVERIFY(done.first().first().toBool());
    // A valid selection isn't active until connected; a bad second report, a
    // failed stream or a malformed id must never reuse the previous session.
    const auto live = QByteArray("live media connection started\n");
    const auto revision = QByteArray(64, 'b');
    const auto entry =
        QByteArray(
            R"({"id":"example.actual","name":"Installed at launch","revision":")") +
        revision + "\"}";
    const auto row = "ui-plugins [" + entry + "]\n";
    for (const auto &report : QList<QByteArray>{
             row, row + live, row + row + live,
             "ui-plugins [" + entry + ',' + entry + "]\n" + live,
             QByteArray(row).replace("example.actual", "core.invalid") + live,
             QByteArray(row).replace(revision, revision.toUpper()) + live,
             QByteArray(row).replace(revision, "00") + live,
             QByteArray(row).replace("Installed at launch", "") + live,
             QByteArray(row).replace("Installed at launch", "spoof\\u202E") +
                 live,
             "ui-plugins [\"example.actual\"]\n" + live, live + row}) {
      QVERIFY(write(exe + ".report", report));
      QVERIFY(client.run("stream", "192.0.2.1", {"3"}));
      QVERIFY(stage.wait());
      const bool valid = report == row + live;
      const QVariantMap running{
          {"example.actual", QString::fromLatin1(revision)}};
      QCOMPARE(client.activePluginIds(),
               valid ? QStringList{"example.actual"} : QStringList{});
      QCOMPARE(client.activePluginNames(),
               valid ? QStringList{"Installed at launch"} : QStringList{});
      QCOMPARE(client.activePluginRevisions(), valid ? running : QVariantMap{});
      client.disconnectLocal();
      QVERIFY(done.wait());
      QVERIFY(client.activePluginIds().isEmpty());
      QVERIFY(client.activePluginNames().isEmpty());
      QVERIFY(client.activePluginRevisions().isEmpty());
    }
    QFile args(exe + ".args");
    QVERIFY(args.open(QIODevice::ReadOnly));
    QCOMPARE(args.readAll(), "stream\n192.0.2.1\n3\n--library-host=61\n--"
                             "launcher-pipe\n--managed-plugins\n");
  }
  void settingsRequireAnAdmittedOwnerAndACompletePage() {
    auto state = QJsonDocument::fromJson(snapshotFrame()).object()["state"].toObject();
    const auto provider = state["providers"].toArray().first().toObject();
    auto page = provider;
    page["revision"] = QString(64, 'b');
    page["invalid"] = false;
    page["overridden"] = QJsonArray{"bias"};
    page["config"] = QJsonObject{{"bias", 1}};
    const QJsonObject spec{{"key", "bias"}, {"label", "Bias"}, {"help", ""},
                           {"kind", "integer"}, {"min", -2}, {"max", 2},
                           {"choices", QJsonArray{}}, {"default", 0}};
    page["settings"] = QJsonArray{spec};
    auto accepts = [&](QJsonArray pages, QString contract = "plugin-settings/1") {
      state["settings"] = QJsonObject{{"contract", contract}, {"pages", pages}};
      return StreamingQt::PluginWire::state(state);
    };
    QVERIFY(accepts({page}));
    QVERIFY(!accepts({page, page}));
    QVERIFY(!accepts({page}, "plugin-settings/2"));
    auto reject = [&](QString name, QJsonValue value) {
      auto invalid = page;
      invalid[name] = value;
      QVERIFY(!accepts({invalid}));
    };
    reject("id", "core.unrelated");
    reject("name", "Lookalike");
    reject("contract", "controller-source/1");
    reject("overridden", QJsonArray{});
    reject("overridden", QJsonArray{"bias", "bias"});
    reject("overridden", QJsonArray{"missing"});
    reject("invalid", true);
    reject("config", QJsonObject{{"bias", 3}});
    reject("config", QJsonObject{{"bias", true}});
    reject("settings", QJsonArray{spec, spec});
    reject("revision", "stale");
  }
  void realPluginBackend() {
    const auto backend = qEnvironmentVariable("STREAMING_TEST_PLUGIN_BACKEND");
    if (backend.isEmpty())
      QSKIP("Set STREAMING_TEST_PLUGIN_BACKEND to the built tsuki executable");
    QTemporaryDir dir;
    QVERIFY(dir.isValid());
    // Run the actual binary in a disposable portable package, never against
    // anyone's user collection (including when the input binary is portable).
    const auto program = dir.filePath("tsuki");
    QVERIFY(QFile::copy(backend, program));
    QVERIFY(write(dir.filePath("portable.dat"), {}));
    LauncherPlugins plugins(program);
    auto expectSuccess = [](LauncherPlugins &p, QString action,
                            QVariantList args = {}) {
      p.run(action, args);
      QTRY_VERIFY_WITH_TIMEOUT(!p.busy(), 10000);
      QVERIFY2(p.ok(), qPrintable(p.code() + ": " + p.message()));
    };
    // Two drawing plugins, listed but never loaded here.
    QVERIFY(QDir(dir.path()).mkdir("core-plugins"));
    const QString zoom = "core.video-draw.zoom", menu = "core.video-draw.menu";
    for (const auto &name : {zoom, menu}) {
      const auto file = dir.filePath("core-plugins/video-draw." + name.section('.', 2) + ".json");
      QVERIFY(write(file, QJsonDocument(QJsonObject{{"id", name}, {"name", name},
          {"contract", "video-draw/1"}, {"claims", QJsonArray{"picture.view"}}}).toJson()));
      QVERIFY(write(dir.filePath("core-plugins/" + name + ".so"), "x"));
    }
    const QString id = "tsuki.shadow-lift", repo = "streaming:collection";
    expectSuccess(plugins, "state");
    QVERIFY(plugins.loaded());
    const auto archive = dir.filePath("Invalid plugin.zip");
    QVERIFY(write(archive, "invalid zip"));
    for (const QString &selector : QStringList{"zip", "zip-prerelease"}) {
      plugins.run("preview", {QUrl::fromLocalFile(archive).toString(), selector});
      QTRY_VERIFY_WITH_TIMEOUT(!plugins.busy(), 10000);
      QCOMPARE(plugins.code(), QString("invalid_package"));
    }
    QVERIFY(plugins.installed().isEmpty());
    QVERIFY(!plugins.available().isEmpty());
    QVERIFY(!plugins.repositories().isEmpty());
    QVERIFY(!plugins.providers().isEmpty());
    const auto question = [&] { return plugins.choices().value(0).toMap(); };
    QCOMPARE(plugins.choices().size(), 1);
    QVERIFY(question()["needed"].toBool() && question()["active"].toList().isEmpty());
    expectSuccess(plugins, "choose", {question()["claim"], menu});
    QVERIFY(!question()["needed"].toBool());
    QCOMPARE(question()["active"].toList(), QVariantList{menu});
    QSignalSpy requests(&plugins, &LauncherPlugins::settingsRequested);
    plugins.showSettings();
    plugins.showSettings("core.grayscale");
    QCOMPARE(requests.size(), 2);
    QCOMPARE(requests.last().first().toString(), "core.grayscale");
    auto settings = [](LauncherPlugins &p, const QString &id) {
      for (const auto &page : p.settingsPages())
        if (page.toMap()["id"].toString() == id) return page.toMap();
      return QVariantMap{};
    };
    auto gray = settings(plugins, "core.grayscale");
    QVERIFY(!gray.isEmpty());
    expectSuccess(plugins, "save-settings",
                  {gray["id"], gray["revision"], QVariantMap{{"strength", 35}}});
    QCOMPARE(settings(plugins, "core.grayscale")["config"].toMap()["strength"].toInt(), 35);
    plugins.run("save-settings", {gray["id"], gray["revision"], "{}"});
    QTRY_VERIFY(!plugins.busy());
    QCOMPARE(plugins.code(), "stale_settings");
    QCOMPARE(settings(plugins, "core.grayscale")["config"].toMap()["strength"].toInt(), 35);
    expectSuccess(plugins, "install", {repo, id});
    QCOMPARE(plugins.installed().size(), 1);
    auto row = plugins.installed().first().toMap();
    QCOMPARE(row["id"].toString(), id);
    QCOMPARE(row["enabled"].toBool(), false);
    QCOMPARE(row["channel"].toString(), QString("stable"));
    expectSuccess(plugins, "channel", {id, repo, "pre-release"});
    QCOMPARE(plugins.installed().first().toMap()["channel"].toString(), QString("pre-release"));
    const auto initialRevision = row["revision"].toString();
    QVERIFY(StreamingQt::PluginWire::fingerprint(initialRevision));
    expectSuccess(plugins, "enable", {id});
    QCOMPARE(plugins.installed().first().toMap()["revision"].toString(),
             initialRevision);
    auto edit = settings(plugins, id);
    QVERIFY(!edit.isEmpty());
    QVERIFY(edit["revision"].toString() != initialRevision);
    expectSuccess(plugins, "save-settings", {id, edit["revision"], QVariantMap{{"strength", 42}}});
    const auto changedRevision =
        plugins.installed().first().toMap()["revision"].toString();
    QVERIFY(StreamingQt::PluginWire::fingerprint(changedRevision));
    QVERIFY(changedRevision != initialRevision);
    LauncherPlugins nextLaunch(program);
    expectSuccess(nextLaunch, "state");
    QCOMPARE(nextLaunch.installed().size(), 1);
    row = nextLaunch.installed().first().toMap();
    QCOMPARE(row["revision"].toString(), changedRevision);
    QCOMPARE(row["channel"].toString(), QString("pre-release"));
    QCOMPARE(row["enabled"].toBool(), true);
    QCOMPARE(row["config"].toMap()["strength"].toInt(), 42);
    nextLaunch.run("configure", {id, "{\"strength\":101}"});
    QTRY_VERIFY(!nextLaunch.busy());
    QVERIFY(!nextLaunch.ok());
    QCOMPARE(nextLaunch.installed().first().toMap(), row);
    expectSuccess(nextLaunch, "disable", {id});
    expectSuccess(nextLaunch, "uninstall", {id});
    QVERIFY(nextLaunch.installed().isEmpty());
  }
  void authenticatedHistory() {
    QTemporaryDir dir;
    QVERIFY(dir.isValid());
    QCoreApplication::setOrganizationName("TsukiTest");
    QCoreApplication::setApplicationName("bridge");
    QSettings::setDefaultFormat(QSettings::IniFormat);
    QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, dir.path());
    QFile fixture(dir.filePath("client"));
    QVERIFY(fixture.open(QIODevice::WriteOnly));
    fixture.write(R"(#!/bin/sh
case "$1" in
ui-library-v3)
  case "$2" in a) id=61;; b) id=62;; *) exit 1;; esac
  printf 'host %s 5043 1\nmeta 0 47984 1 0    \n4294967294 0 41\n3 0 42\n' "$id";;
ui-pair-v1) printf 'Enter PIN 0037 on the verified host now (this client waits up to 9 minutes).\nui-pair-qr %0441d\nui-pair-qr malformed\n' 0 >&2; exit 1;;
stream)
  if [ "$3" = 3 ] && [ "$4" = --wait ]; then
    echo 'ui-warning vrr'; echo 'ui-warning ullm-rate 144 144 130 1 1'
    echo 'ui-stage Test transport'; read -r line || exit 0; exit 1
  fi
  [ "$3" = 4294967294 ] && [ "$4" = --library-host=61 ] || exit 1
  echo 'live media connection started';;
esac
)");
    fixture.close();
    QVERIFY(
        fixture.setPermissions(QFileDevice::ReadOwner | QFileDevice::ExeOwner));
    Client client(fixture.fileName());
    QSignalSpy done(&client, &Client::done),
        snapshots(&client, &Client::snapshot),
        live(&client, &Client::streamConnected);
    auto run = [&](QString cmd, QString ep, QStringList args = {}) {
      done.clear();
      return client.run(cmd, ep, args) && done.wait(3000) &&
             done.first().first().toBool();
    };
    QSignalSpy qr(&client, &Client::pairingQr), pin(&client, &Client::pairingPin),
        messages(&client, &Client::message);
    QVERIFY(!run("pair", "a"));
    QCOMPARE(pin.first().first().toString(), QString("0037"));
    QCOMPARE(qr.count(), 1);
    QCOMPARE(qr.first()[1].toInt(), 21);
    QVERIFY(messages.isEmpty());
    QVERIFY(run("ui-library-v3", "a"));
    QCOMPARE(snapshots.count(), 1);
    client.selectApp("4294967294");
    client.setDirect("4294967294");
    client.setHidden("4294967294", true);
    QVERIFY(client.hiddenApps().isEmpty());
    QSignalSpy stage(&client, &Client::stageChanged);
    QSignalSpy warnings(&client, &Client::launchWarning);
    done.clear();
    QVERIFY(client.run("stream", "a", {"3", "--wait"}));
    QVERIFY(stage.wait(3000));
    QCOMPARE(warnings.count(), 2);
    QCOMPARE(warnings.first().first().toString(), QString("vrr"));
    QCOMPARE(warnings.last().first().toString(), QString("ullm-rate 144 144 130 1 1"));
    client.disconnectLocal();
    QVERIFY(done.wait(3000));
    QVERIFY(done.first().first().toBool());
    QVERIFY(!run("stream", "a", {"3"}));
    QVERIFY(client.recentIds().isEmpty());
    QVERIFY(run("stream", "a", {"4294967294"}));
    QVERIFY(run("stream", "a", {"4294967294"}));
    QCOMPARE(live.count(), 2);
    QCOMPARE(client.recentIds(), QStringList{"4294967294"});
    QVERIFY(!run("restore-library", "b"));
    QCOMPARE(snapshots.count(), 1);
    QVERIFY(!client.run("stream", "b", {"4294967294"}));
    QVERIFY(run("ui-library-v3", "b"));
    QVERIFY(client.recentIds().isEmpty());
    QVERIFY(client.directApp().isEmpty());
    QCOMPARE(snapshots.last()[2].toString(), QString());
    QVERIFY(run("ui-library-v3", "a"));
    QCOMPARE(snapshots.last()[2].toString(), QString("4294967294"));
    QVERIFY(!run("ui-library-v3", "failed"));
    QVERIFY(!client.run("stream", "a", {"4294967294"}));
  }
};
QTEST_GUILESS_MAIN(LibraryBridgeTest)
#include "test_library_bridge.moc"
