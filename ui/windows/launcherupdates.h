#pragma once

#include <QDesktopServices>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMetaEnum>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QRegularExpression>
#include <QSettings>
#include <QTimer>
#include <functional>

class LauncherUpdates final : public QObject {
  Q_OBJECT
  Q_PROPERTY(QString version READ version CONSTANT)
  Q_PROPERTY(QString stateName READ stateName NOTIFY changed)
  Q_PROPERTY(QString pendingVersion READ pendingVersion NOTIFY changed)
  Q_PROPERTY(bool automaticChecks READ automaticChecks WRITE setAutomaticChecks
                 NOTIFY automaticChecksChanged)
  Q_PROPERTY(bool notifyPrereleases READ notifyPrereleases WRITE
                 setNotifyPrereleases NOTIFY notifyPrereleasesChanged)
public:
  enum State {
    Idle,
    Checking,
    Available,
    Current,
    Failed,
    Unconfigured,
    Dismissed
  };
  Q_ENUM(State)
  using OpenUrl = std::function<bool(const QUrl &)>;

  static QString platformName() {
#if defined(Q_OS_WIN)
    return "Windows";
#elif defined(Q_OS_MACOS)
    return "macOS";
#else
    return "Linux";
#endif
  }

  LauncherUpdates(QNetworkAccessManager &network, QString repo, QString version,
                  QString arch, OpenUrl open = QDesktopServices::openUrl,
                  QString platform = platformName())
      : network(network), repo(std::move(repo)), installed(std::move(version)),
        arch(std::move(arch)), platform(std::move(platform)), open(std::move(open)) {
    daily.setInterval(24 * 60 * 60 * 1000);
    connect(&daily, &QTimer::timeout, this, &LauncherUpdates::check);
    deadline.setSingleShot(true);
    connect(&deadline, &QTimer::timeout, this, [this] { finish(Failed); });
  }
  ~LauncherUpdates() override { disposeReply(); }

  QString version() const { return installed; }
  State state() const { return status; }
  QString stateName() const {
    return QString::fromLatin1(QMetaEnum::fromType<State>().valueToKey(status));
  }
  QString pendingVersion() const {
    return status == Available ? candidate.version : QString{};
  }
  bool automaticChecks() const {
    return settings.value("launcher/v1/automaticReleaseChecks", true).toBool();
  }
  void start() {
    if (automaticChecks() && !daily.isActive()) {
      daily.start();
      check();
    }
  }
  void setAutomaticChecks(bool enabled) {
    if (enabled == automaticChecks())
      return;
    settings.setValue("launcher/v1/automaticReleaseChecks", enabled);
    if (enabled)
      start();
    else
      daily.stop();
    emit automaticChecksChanged();
  }
  bool notifyPrereleases() const {
    return settings.value("launcher/v1/notifyPrereleases", false).toBool();
  }
  void setNotifyPrereleases(bool enabled) {
    if (enabled == notifyPrereleases())
      return;
    settings.setValue("launcher/v1/notifyPrereleases", enabled);
    if (status != Checking)
      finish(Idle);
    emit notifyPrereleasesChanged();
    if (daily.isActive())
      check();
  }
  Q_INVOKABLE bool openSetupGuide() const {
    return open(QUrl(
        "https://github.com/moonlight-stream/moonlight-docs/wiki/Setup-Guide"));
  }
  Q_INVOKABLE bool openCommunity() const {
    return open(QUrl("https://moonlight-stream.org/discord"));
  }
  Q_INVOKABLE bool openDownload() const {
    // Hand off to the browser. No data is installed and the offer stays
    // pending.
    return status == Available && open(QUrl("https://github.com/" + repo +
                                            "/releases/tag/" + candidate.tag));
  }
  Q_INVOKABLE void dismiss() {
    if (status != Available)
      return;
    auto seen = settings.value(dismissalKey()).toStringList();
    seen.removeAll(candidate.version);
    seen.prepend(candidate.version);
    settings.setValue(dismissalKey(), seen.mid(0, 64));
    settings.sync();
    finish(Dismissed);
  }
  Q_INVOKABLE void check() {
    if (status == Checking || status == Available)
      return;
    static const QRegularExpression repoPattern(
        R"(\A[A-Za-z0-9-]+/[A-Za-z0-9_-][A-Za-z0-9_.-]*\z)");
    if (!repoPattern.match(repo).hasMatch() || parse(installed).isEmpty() ||
        arch.isEmpty()) {
      finish(Unconfigured);
      return;
    }
    releases = {};
    page = 1;
    deadline.start(15000);
    status = Checking;
    emit changed();
    requestPage();
  }
signals:
  void changed();
  void notifyPrereleasesChanged();
  void automaticChecksChanged();

private:
  struct Release {
    QString tag;
    QString version;
  };

  // Ordered SemVer tags only; optional 'v'; build metadata is not accepted.
  static QStringList parse(const QString &version) {
    static const QRegularExpression pattern(
        R"(\A(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?\z)");
    if (version.size() > 128)
      return {};
    const auto match = pattern.match(version);
    if (!match.hasMatch())
      return {};
    auto parts = match.capturedTexts().mid(1, 3);
    if (!match.captured(4).isEmpty()) {
      for (const auto &part : match.captured(4).split('.')) {
        if (numeric(part) && part.size() > 1 && part.startsWith('0'))
          return {};
        parts.append(part);
      }
    }
    return parts;
  }
  static bool numeric(const QString &s) {
    for (auto c : s)
      if (c < '0' || c > '9')
        return false;
    return true;
  }
  static bool newer(const QStringList &a, const QStringList &b) {
    for (int i = 0; i < 3; ++i) {
      if (a[i].size() != b[i].size())
        return a[i].size() > b[i].size();
      if (a[i] != b[i])
        return a[i] > b[i];
    }
    if (a.size() == 3 || b.size() == 3)
      return a.size() == 3 && b.size() > 3;
    for (int i = 3; i < qMin(a.size(), b.size()); ++i) {
      if (a[i] == b[i])
        continue;
      const bool an = numeric(a[i]), bn = numeric(b[i]);
      if (an != bn)
        return bn;
      if (an && a[i].size() != b[i].size())
        return a[i].size() > b[i].size();
      return a[i] > b[i];
    }
    return a.size() > b.size();
  }
  QString dismissalKey() const {
    return "launcher/v1/dismissedUpdates/" + repo.toLower() + "/" + arch;
  }
  void selectRelease() {
    Release best;
    auto bestVersion = parse(installed);
    for (const auto &entry : releases) {
      const auto release = entry.toObject();
      if (!release.value("draft").isBool() ||
          !release.value("prerelease").isBool() ||
          !release.value("tag_name").isString() ||
          !release.value("assets").isArray()) {
        finish(Failed);
        return;
      }
      const auto tag = release.value("tag_name").toString();
      const auto version = tag.startsWith('v') ? tag.mid(1) : tag;
      const auto parsed = parse(version);
      if (release.value("draft").toBool() || parsed.isEmpty() ||
          !newer(parsed, bestVersion) ||
          (!notifyPrereleases() &&
           (parsed.size() > 3 || release.value("prerelease").toBool())))
        continue;
      const auto portable = QString("Tsuki-%1-%2-%3.zip").arg(platform, arch, version);
      for (const auto &entry : release.value("assets").toArray()) {
        const auto asset = entry.toObject();
        const auto name = asset.value("name").toString();
        const bool windows = platform == "Windows";
        if ((name == portable || (windows && arch == "x64" && name == "TsukiSetup.exe")) &&
            asset.value("state").toString() == "uploaded" &&
            asset.value("size").toDouble() > 0) {
          best = {tag, version};
          bestVersion = parsed;
          break;
        }
      }
    }
    if (best.version.isEmpty()) {
      finish(Current);
    } else if (settings.value(dismissalKey())
                   .toStringList()
                   .contains(best.version)) {
      finish(Dismissed);
    } else {
      candidate = best;
      finish(Available);
    }
  }
  void requestPage() {
    QNetworkRequest request(QUrl(
        QString("https://api.github.com/repos/%1/releases?per_page=100&page=%2")
            .arg(repo)
            .arg(page)));
    request.setRawHeader("Accept", "application/vnd.github+json");
    request.setRawHeader("User-Agent", "Tsuki/" + installed.toLatin1());
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute,
                         QNetworkRequest::ManualRedirectPolicy);
    request.setAttribute(QNetworkRequest::CookieLoadControlAttribute,
                         QNetworkRequest::Manual);
    request.setAttribute(QNetworkRequest::CookieSaveControlAttribute,
                         QNetworkRequest::Manual);
    reply = network.get(request);
    reply->setReadBufferSize(64 * 1024);
    connect(reply, &QNetworkReply::readyRead, this, [this] { readReply(); });
    connect(reply, &QNetworkReply::finished, this, [this] {
      if (!readReply())
        return;
      if (reply->error() != QNetworkReply::NoError ||
          reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt() !=
              200) {
        finish(Failed);
        return;
      }
      const auto data = QJsonDocument::fromJson(body);
      disposeReply();
      const auto entries = data.array();
      if (!data.isArray() || entries.size() > 100) {
        finish(Failed);
        return;
      }
      for (const auto &entry : entries)
        releases.append(entry);
      if (entries.size() < 100)
        selectRelease();
      else if (++page <= 5)
        requestPage();
      else
        finish(Failed);
    });
  }
  bool readReply() {
    if (body.size() + reply->bytesAvailable() > 2 * 1024 * 1024) {
      finish(Failed);
      return false;
    }
    if (reply->bytesAvailable())
      body += reply->readAll();
    return true;
  }
  void disposeReply() {
    if (reply) {
      reply->disconnect(this);
      if (!reply->isFinished())
        reply->abort();
      reply->deleteLater();
      reply = nullptr;
    }
    body.clear();
  }
  void finish(State state) {
    deadline.stop();
    disposeReply();
    releases = {};
    status = state;
    if (state != Available)
      candidate = {};
    emit changed();
  }
  QNetworkAccessManager &network;
  const QString repo, installed, arch, platform;
  OpenUrl open;
  QSettings settings;
  QTimer deadline, daily;
  State status = Idle;
  Release candidate;
  QNetworkReply *reply = nullptr;
  QByteArray body;
  QJsonArray releases;
  int page = 1;
};
