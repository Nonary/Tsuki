#pragma once
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QStandardPaths>
#include <QSettings>
#include <QUuid>

// Only the stream child is attached. Never log its arguments, stdin, or
// another command's pipes (notably pairing and authenticated library data).
class StreamLog {
  QFile file;
  bool truncated = false;
  static QByteArray stamp() {
    return QDateTime::currentDateTimeUtc().toString(Qt::ISODateWithMs).toLatin1();
  }
  bool record(const QByteArray &label, const QByteArray &bytes) {
    const auto header = stamp() + " " + label + ": ";
    return file.write(header) == header.size() && file.write(bytes) == bytes.size() &&
           (bytes.endsWith('\n') || file.write("\n", 1) == 1) && file.flush();
  }
public:
  bool start() {
    file.close();
    truncated = false;
    auto base = QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation);
#ifdef Q_OS_WIN
    if (QSettings::defaultFormat() == QSettings::IniFormat)
      base = QFileInfo(QSettings().fileName()).absolutePath();
#endif
    QDir dir(base + "/logs");
    if (base.isEmpty() || !dir.mkpath(".")) return false;
    auto time = QDateTime::currentDateTimeUtc().toString("yyyyMMdd-HHmmss-zzz");
    file.setFileName(dir.filePath("stream-" + time + "-" + QUuid::createUuid().toString(QUuid::WithoutBraces) + ".log"));
    if (!file.open(QIODevice::WriteOnly | QIODevice::NewOnly, QFileDevice::ReadOwner | QFileDevice::WriteOwner)) return false;
    const auto old = dir.entryList({"stream-*.log"}, QDir::Files, QDir::Name | QDir::Reversed);
    for (int i = 10; i < old.size(); ++i) if (dir.filePath(old[i]) != file.fileName()) dir.remove(old[i]);
    return record("launcher", "starting stream");
  }
  bool data(const QByteArray &channel, const QByteArray &bytes) {
    if (!file.isOpen() || bytes.isEmpty() || truncated) return true;
    const auto room = qMax<qint64>(0, 8 * 1024 * 1024 - file.pos());
    if (bytes.size() <= room) return record(channel, bytes);
    truncated = true;
    return record(channel, bytes.first(room)) && record("launcher", "output limit reached");
  }
  bool finish(const QByteArray &reason) {
    const bool ok = !file.isOpen() || record("launcher", reason);
    file.close();
    return ok;
  }
};
