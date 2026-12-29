// Optional test for an installed Gamepad UI. The package runs in the real
// scene sandbox. Respond to its queries with one synthetic PC and game.
#include "isolated/scene.h"
#include "isolated/sandbox.h"
#include <qt/launcherscene.h>
#include <QCoreApplication>
#include <QElapsedTimer>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QThread>
#include <QtEndian>
#include <cstdio>
#include <cstring>

static bool exercise(QProcess &worker, const QString &owner) {
  constexpr int width = 1280, height = 720, frameBytes = width * height * 4;
  const QString ep = "192.0.2.1", identity = "test", title = "Test PC", id = "42";
  auto send = [&](const QJsonObject &request) {
    worker.write(QJsonDocument(request).toJson(QJsonDocument::Compact) + '\n');
  };
  auto rpc = [&](const QJsonObject &data) { send({{"kind", "rpc"}, {"body", data}}); };
  auto press = [&](const QString &button) {
    send({{"kind", "button"}, {"family", "xbox"}, {"button", button}});
  };
  auto frame = [&] { send({{"kind", "frame"}, {"w", width}, {"h", height}}); };
  send({{"kind", "init"}, {"id", owner},
        {"state", QJsonObject{{"op", "init"}, {"autoDiscovery", true}, {"reducedMotion", true}}}});

  enum Stage { Start, Warmup, Computers, Settings, Back, Library, Games, Launch };
  Stage stage = Start;
  bool ready = false, scanned = false, checked = false;
  QByteArray pending, image, computerScreen;
  QElapsedTimer timer, gesture;
  qint64 libraryUs = 0;
  int copies = 0, unchanged = 0;
  timer.start();
  auto read = [&] {
    if (worker.bytesAvailable() || worker.waitForReadyRead(1000))
      pending += worker.read(65536);
  };
  while (timer.elapsed() < 20000) {
    if (worker.state() == QProcess::NotRunning || worker.bytesToWrite() > Isolated::maxRequest)
      return false;
    if (pending.size() < 8) {
      read();
      continue;
    }
    const auto w = qFromLittleEndian<quint32>(pending.constData());
    const auto h = qFromLittleEndian<quint32>(pending.constData() + 4);
    if (w ? (w != width || h != height) : (!h || h > Isolated::maxReply)) return false;
    const auto size = w ? frameBytes : int(h);
    if (pending.size() < 8 + size) {
      read();
      continue;
    }
    const auto bytes = pending.mid(8, size);
    pending.remove(0, 8 + size);
    const auto data = w ? QJsonObject{} : QJsonDocument::fromJson(bytes).object();
    if (data["kind"] == "display") continue;
    if (w || data["kind"] == "same") {
      if (w) { ++copies; image = bytes; }
      else ++unchanged;
      if (image.isEmpty()) return false;
      // Allow deferred layout and the initial resize to settle in the worker.
      if (stage == Warmup) stage = Computers;
      else if (stage == Computers) {
        if (!std::memcmp(image.constData(), image.constData() + 4, image.size() - 4))
          return false; // Uniform startup background.
        computerScreen = image;
        press("north");
        stage = Settings;
      } else if (stage == Settings) {
        if (computerScreen == image) return false;
        press("east");
        stage = Back;
      } else if (stage == Back || stage == Games) {
        if (stage == Games && image == computerScreen) return false;
        gesture.start();
        press("south");
        stage = stage == Back ? Library : Launch;
        continue;
      } else return false;
    } else if (data["kind"] == "ready") {
      ready = true;
      send({{"kind", "gamepad"}, {"value", true}});
    } else if (data["kind"] == "rpc") {
      const auto body = data["body"].toObject();
      if (body["op"] == "scan") {
        scanned = true;
        rpc({{"op", "candidate"}, {"ep", ep}, {"name", title}});
        rpc({{"op", "finished"}});
      } else if (stage == Launch && body["op"] == "launcher.action/1" && body["action"] == "loadStream") {
        // A migrated scene loads approved game settings before deriving its
        // launch bitrate. The fixture has no explicit overrides.
        const auto scope = body["body"].toObject();
        if (scope["ep"] != ep || scope["app"] != id || body["seq"].toInt() <= 0) return false;
        rpc({{"op", "launcher.reply/1"}, {"action", "loadStream"}, {"seq", body["seq"]},
             {"ok", true}, {"value", QJsonObject{{"ep", ep}, {"app", id}, {"overrides", QJsonObject{}}}}});
        continue;
      } else if (body["ep"] != ep) return false;
      else if (body["op"] == "check") {
        checked = true;
        rpc({{"op", "availability"}, {"ep", ep}, {"state", "paired"}, {"identity", identity}});
        if (stage != Start) continue;
      } else if (stage == Library && body["op"] == "run" && body["cmd"] == "ui-library-v3") {
        libraryUs = gesture.nsecsElapsed() / 1000;
        const QJsonObject game{{"name", "Sample Game"}, {"appid", id}, {"running", false}};
        rpc({{"op", "snapshot"}, {"ep", ep}, {"identity", identity}, {"name", title},
             {"games", QJsonArray{game}}, {"selected", id}, {"idle", true}});
        rpc({{"op", "done"}, {"ok", true}});
        stage = Games;
      } else if (stage == Launch && body["op"] == "run" && body["cmd"] == "stream") {
        const auto launchUs = gesture.nsecsElapsed() / 1000;
        std::printf("library_us=%lld launch_us=%lld rgb32_frames=%d unchanged=%d pixel_bytes=%d\n",
                    static_cast<long long>(libraryUs), static_cast<long long>(launchUs),
                    copies, unchanged, copies * frameBytes);
        const auto args = body["args"].toArray();
        return args.size() >= 8 && args[0] == id && args[1] == "--launch";
      } else return false;
    } else return false;
    if (stage == Start && ready && scanned && checked) stage = Warmup;
    if (stage == Start) continue;
    if (worker.bytesToWrite() && !worker.waitForBytesWritten(1000)) return false;
    QThread::msleep(300);
    frame();
  }
  return false;
}

int main(int argc, char **argv) {
  QCoreApplication::setOrganizationName("Tsuki");
  QCoreApplication::setApplicationName("Tsuki");
#ifdef Q_OS_LINUX
  if (argc >= 2 && QByteArray(argv[1]) == "--isolated-scene")
    return Isolated::runWorker(argc, argv);
#endif
  QCoreApplication app(argc, argv);
  if (argc != 2) return 2;
  const auto package = QDir(QDir(argv[1]).absolutePath());
  const auto owner = StreamingQt::launcherBindingId(package);
  if (owner.isEmpty()) return 2;
  QProcess worker;
  // Keep all three pipes for the Windows companion. Drain diagnostics
  // without retaining them or forwarding untrusted bytes to the terminal.
  QObject::connect(&worker, &QProcess::readyReadStandardError, &worker,
                   [&] { worker.readAllStandardError(); });
  if (!Isolated::start(worker, package, owner, false)) return 3;
  const bool ok = exercise(worker, owner);
  worker.closeReadChannel(QProcess::StandardOutput);
  worker.closeWriteChannel();
  if (!worker.waitForFinished(3000) || worker.exitCode() || worker.exitStatus() != QProcess::NormalExit)
    return 4;
  if (!ok) return 5;
  std::puts("PASS isolated Gamepad UI exercised discovery, settings, controller input, library and launch request");
}
