#pragma once

// The Qt test executable dispatches to this helper only from a staged copy
// in its own temporary directory. No shell, device, network client or
// application backend is involved in these trusted bridge tests.
#include <QCoreApplication>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <cstdio>
#ifdef Q_OS_WIN
#include <fcntl.h>
#include <io.h>
#endif

namespace BridgeFixture {
inline QString install(const QString &directory, const QString &role = "mock-companion") {
  QString target = QDir(directory).filePath(role);
#ifdef Q_OS_WIN
  target.append(".exe");
#endif
  return QFile::copy(QCoreApplication::applicationFilePath(), target) ? target : QString{};
}

inline int run() {
  const auto path = QCoreApplication::applicationFilePath();
  const auto role = QFileInfo(path).completeBaseName();
  const auto root = QString::fromUtf8(qgetenv("TSUKI_BRIDGE_FIXTURE"));
  if (!QDir::isAbsolutePath(root)) return 1;
  const QDir dir(role == "mock-provider" ? QDir(root).filePath("provider") : root);
  if (QFileInfo(path).absoluteDir() != dir) return 1;
  const auto args = QCoreApplication::arguments().mid(1);
  const auto cmd = args.value(0);
  const QString endpoint = "192.0.2.4";
#ifdef Q_OS_WIN
  _setmode(_fileno(stdin), _O_BINARY);
  _setmode(_fileno(stdout), _O_BINARY);
  _setmode(_fileno(stderr), _O_BINARY);
#endif
  auto output = [](const QByteArray &bytes, FILE *stream = stdout) {
    return std::fwrite(bytes.constData(), 1, size_t(bytes.size()), stream) == size_t(bytes.size()) &&
           std::fflush(stream) == 0 ? 0 : 1;
  };
  auto receipt = [&](const QString &suffix, const QByteArray &data, bool append = false) {
    QFile file(path + suffix);
    return file.open(QFile::WriteOnly | (append ? QFile::Append : QFile::Truncate)) &&
           file.write(data) == data.size() && file.flush();
  };
  if (role == "mock-settings") {
    if (args.mid(0, 2) != QStringList{"plugins", "manage"}) return 1;
    if (args.mid(2) != QStringList{"state"}) {
      receipt(".write", args.join(' ').toUtf8() + '\n');
      return 1;
    }
    QFile inventory(path + ".inventory");
    return inventory.open(QFile::ReadOnly) ? output(inventory.read(8192)) : 1;
  }
  if (role == "mock-provider") {
    const QByteArray address(512, 'a'), game(512, 'b');
    if (args.value(1).toUtf8() != address) return 1;
    if (cmd == "ui-library-v3")
      return output("{\"name\":\"Sample\",\"identity\":\"example\",\"idle\":true,"
                    "\"apps\":[{\"name\":\"Game\",\"id\":\"" + game + "\",\"running\":false}]}\n");
    return cmd == "stream" && args.value(2).toUtf8() == game &&
           receipt(".played", address + '\n' + game + '\n') ? 0 : 1;
  }
  if (role != "mock-companion") return 1;
  if (cmd == "ui-calibration-v1") {
    if (args.mid(2, 3) != QStringList{endpoint, "61", "60"}) return 1;
    const auto op = args.value(1).toUtf8();
    const auto proof = QByteArray("0123456789abcdef").repeated(4);
    if (!receipt(".calibrated", op + '\n', true)) return 1;
    if (op == "bandwidth" && args.mid(5) == QStringList{"1"})
      return output("budget " + proof + " 100000 100000 120000 125 21910 21910\n");
    if (op == "decoder" && args.mid(5) == QStringList{"1", QString::fromLatin1(proof), "100000"}) {
      QByteArray cells = "testing 3\n";
      for (int i = 0; i < 16; ++i)
        cells += "cell " + QByteArray::number(i) +
                 (i == 3 ? " measured 95000 80000 3 1 19.000\n" : " unavailable hdr\n");
      return output(cells);
    }
    if (op == "verify" && args.mid(5) == QStringList{QString::fromLatin1(proof), "pyrowave"})
      return output("verified " + proof + '\n');
    return 1;
  }
  QFile input;
  if (cmd == "ui-controllers-v1" && args.size() == 1)
    return output(R"({"provider":"core.fixture","controllers":[{"id":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","family":"xbox","visible":true,"telemetry":false,"telemetryAvailable":false},{"id":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","family":"xbox","visible":true,"telemetry":false,"telemetryAvailable":true}]})");
  if (cmd == "ui-controllers-set-v1" && args.size() == 1) {
    if (!input.open(stdin, QFile::ReadOnly) || !receipt(".controllers", input.read(8193))) return 1;
    return output(R"({"provider":"core.fixture","controllers":[{"id":"cccccccccccccccccccccccccccccccc","family":"xbox","visible":true,"telemetry":true,"telemetryAvailable":true},{"id":"dddddddddddddddddddddddddddddddd","family":"xbox","visible":false,"telemetry":false,"telemetryAvailable":false}]})");
  }
  if (args.value(1) != endpoint) return 1;
  if (cmd == "ui-status-v1" && args.size() == 2) return output("paired 61\n");
  if (cmd == "probe" && args.size() == 2) {
    output("private diagnostic\n", stderr);
    return output("unverified host: \"secret\", ID \"private\", state \"busy\", app 42, version \"2.6\", HTTPS port 47984, paired true\n");
  }
  if (cmd == "test-network" && args.size() == 2) {
    if (!receipt(".test", args.join(' ').toUtf8() + '\n')) return 1;
    output("private diagnostic\n", stderr);
    return output("Test infrastructure unreachable; the result is inconclusive.\n");
  }
  if (cmd == "ui-operation-v1" && args.mid(2) == QStringList{"61"}) {
    if (!input.open(stdin, QFile::ReadOnly)) return 1;
    const auto call = input.read(512);
    bool accepted = call == R"({"operation":"sample"})";
    const auto conditional = QJsonDocument::fromJson(call).object();
    if (conditional.size() == 3 && conditional["operation"] == "sample" &&
        conditional["if_none_match"] == QStringLiteral("\"v1\"") && conditional["range"].isArray()) {
      const auto range = conditional["range"].toArray();
      accepted = range == QJsonArray{0, 15};
    }
    if (!accepted || !receipt(".read", call)) return 1;
    return output(R"({"status":409,"body":"616263","private":"hidden"})");
  }
  if (cmd == "ui-quit-session-v1" && args.mid(2) ==
      QStringList{"42", "core.multiseat", "0123456789abcdef0123456789abcdef", "61"})
    return receipt(".quit", args.join(' ').toUtf8() + '\n') ? 0 : 1;
  const bool extended = QFileInfo::exists(path + ".extended");
  if (cmd == "ui-library-v3" && args.size() == 2) {
    QByteArray data = "host 61 5043 1\nmeta 0 48084 1 0     1\n";
    if (extended) {
      data += "multiseat local 0 42 0123456789abcdef0123456789abcdef\n";
      data += "fields " + QByteArray(R"({"fields":{"Hint":["one","two"]},"overflow":["LongList"]})").toHex() + '\n';
    }
    return output(data + "42 0 41\n");
  }
  if (cmd == "ui-pair-v1" && args.size() == 2) {
    if (!input.open(stdin, QFile::ReadOnly)) return 1;
    output("Enter PIN 1234 on the verified host now\n", stderr);
    input.readLine(64); // wait for the trusted dialog to cancel the helper
    return 1;
  }
  if (cmd == "stream" && args.value(2) == "42" && args.contains("--library-host=61")) {
    if (!receipt(".args", args.join('\n').toUtf8() + '\n')) return 1;
    if (extended) output("ui-fields " + QByteArray(R"({"fields":{"Hint":["one","two"]}})").toHex() + '\n');
    return output("live media connection started\n");
  }
  return 1;
}
} // namespace BridgeFixture
