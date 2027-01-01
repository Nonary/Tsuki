#pragma once

#include "clientbridge.h"
#include "confirmation.h"
#include <QElapsedTimer>
#include <QUuid>

// One broker per selected launcher activation. Both the linked scene and
// the private worker pipe use the same contract. No identity, file, program,
// network destination, MAC or device handle is accepted from the caller.
class LauncherBroker final : public QObject {
  using Send = StreamingQt::LauncherActions::Send;
  Client &client;
  Isolated::Confirmation &prompt;
  Send send;
  std::function<bool()> active;
  std::function<bool(const QString &)> sharedLibrary;
  QElapsedTimer period;
  int lastSeq = 0, requests = 0;
  QJsonObject pending;
  QHash<QString, QString> handles;
  QJsonArray snapshot;
  QString provider;
  QProcess controllers;
  QTimer deadline;
  QJsonArray expected;
  bool failed = false, revoked = false;
  bool watching = false, invalidated = false;
  const QPropertyNotifier controllerChanges;

  bool available() const { return !revoked && active() && client.actionsAvailable(); }
  static bool keys(const QJsonObject &body, std::initializer_list<const char *> names) {
    if (body.size() != qsizetype(names.size())) return false;
    for (auto key : names) if (!body.contains(key)) return false;
    return true;
  }
  static QJsonObject response(int seq, const QString &action, bool ok, const QJsonObject &value = {}) {
    return {{"op", "launcher.reply/1"}, {"seq", seq}, {"action", action},
            {"ok", ok}, {"value", value}};
  }
  void notifyInvalidation() {
    if (revoked || !invalidated || !pending.isEmpty()) return;
    invalidated = false;
    send({{"op", "launcher.controllersChanged/1"}});
  }
  void invalidateControllers() {
    if (revoked || !watching) return;
    // The pending prompt remains exactly as reviewed. Its captured rows
    // cannot be submitted after this point, even if the old count returns.
    watching = false;
    handles.clear();
    snapshot = {};
    invalidated = true;
    if (pending.isEmpty()) QTimer::singleShot(0, this, &LauncherBroker::notifyInvalidation);
  }
  void finish(bool ok, const QJsonObject &value = {}) {
    if (pending.isEmpty()) return;
    const auto job = std::exchange(pending, {});
    if (invalidated) QTimer::singleShot(0, this, &LauncherBroker::notifyInvalidation);
    send(response(job["seq"].toInt(), job["action"].toString(), ok, value));
  }
  void listResult(bool ok) {
    deadline.stop();
    if (revoked || pending.isEmpty()) return;
    const auto output = controllers.read(8193);
    const auto result = QJsonDocument::fromJson(output).object();
    const auto list = result["controllers"].toArray();
    const auto selected = result["provider"].toString();
    const bool write = pending.value("action") == "saveControllers";
    watching = false;
    if (write && ok) QCoreApplication::instance()->setProperty("controllerPolicyChanged", true);
    QHash<QString, QString> next;
    QJsonArray rows;
    if (invalidated || !ok || failed || !available() || output.size() > 8192 || !result["controllers"].isArray() ||
        list.size() > 16 || (write && list.size() != expected.size())) return finish(false);
    static const QRegularExpression opaque(R"(\A[a-f0-9]{32}\z)");
    static const QRegularExpression providerId(R"(\A[A-Za-z0-9][A-Za-z0-9_.-]{0,63}\z)");
    if ((result.contains("provider") &&
         (!providerId.match(selected).hasMatch() || selected.endsWith('.'))) ||
        (write && provider != selected)) return finish(false);
    static const QStringList families{"standard", "steam", "nintendo", "xbox", "playstation"};
    for (qsizetype i = 0; i < list.size(); ++i) {
      const auto row = list[i].toObject();
      const auto raw = row["id"].toString(), family = row["family"].toString();
      if (!opaque.match(raw).hasMatch() || !families.contains(family) ||
          !row["visible"].isBool() || !row["telemetry"].isBool() ||
          !row["telemetryAvailable"].isBool() || next.values().contains(raw) ||
          (row["telemetryAvailable"].toBool() && selected.isEmpty()) ||
          (row["telemetry"].toBool() && (!row["visible"].toBool() || !row["telemetryAvailable"].toBool())))
        return finish(false);
      if (write) {
        const auto want = expected[i].toObject();
        if (want["visible"] != row["visible"] ||
            want["telemetry"] != row["telemetry"]) return finish(false);
      }
      // A receipt replaces the entire snapshot. A handle can never refer
      // to a controller in a previous snapshot or another launcher.
      const auto alias = QUuid::createUuid().toString(QUuid::Id128);
      next.insert(alias, raw);
      rows.append(QJsonObject{{"id", alias}, {"family", family}, {"visible", row["visible"]},
                              {"telemetry", row["telemetry"]},
                              {"telemetryAvailable", row["telemetryAvailable"]}});
    }
    handles.swap(next);
    snapshot = rows;
    provider = selected;
    watching = true; // including an approved empty list
    finish(true, {{"controllers", rows}});
  }

  void startControllers(const QJsonArray &rows) {
    if (!available() || controllers.state() != QProcess::NotRunning ||
        (!rows.isEmpty() && !watching)) return finish(false);
    handles.clear();
    snapshot = {};
    expected = rows;
    failed = false;
    watching = true; // a change during the command also expires the receipt
    controllers.start(client.trustedProgram(),
                      {rows.isEmpty() ? "ui-controllers-v1" : "ui-controllers-set-v1"});
    if (!rows.isEmpty()) {
      const auto input = QJsonDocument(QJsonObject{{"controllers", rows}}).toJson(QJsonDocument::Compact);
      if (controllers.write(input) != input.size()) {
        failed = true;
        controllers.kill();
      }
    }
    controllers.closeWriteChannel();
    deadline.start(10000);
  }

  void changeControllers(const QJsonObject &body) {
    const auto list = body["controllers"].toArray();
    if (!keys(body, {"controllers"}) || list.isEmpty() || list.size() != handles.size())
      return finish(false);
    auto unused = handles;
    QJsonArray rows;
    QStringList order;
    bool telemetry = false;
    for (const auto &entry : list) {
      const auto item = entry.toObject();
      const auto id = item["id"].toString();
      if (!keys(item, {"id", "visible", "telemetry"}) || !unused.contains(id) ||
          !item["visible"].isBool() || !item["telemetry"].isBool()) return finish(false);
      const bool share = item["telemetry"].toBool();
      rows.append(QJsonObject{{"id", unused.take(id)}, {"visible", item["visible"]}, {"telemetry", share}});
      for (qsizetype i = 0; i < snapshot.size(); ++i) {
        const auto old = snapshot[i].toObject();
        if (old["id"] != id) continue;
        if (share && (!item["visible"].toBool() || !old["telemetryAvailable"].toBool())) return finish(false);
        telemetry |= share && !old["telemetry"].toBool();
        order << tr("%1. %2 #%3 – %4%5").arg(rows.size()).arg(old["family"].toString()).arg(i + 1)
                 .arg(item["visible"].toBool() ? tr("visible") : tr("hidden"), share ? tr(", share data") : "");
      }
    }
    if (!telemetry) return startControllers(rows);
    QString message = tr("Save this controller order for navigation and playback?\n") + order.join('\n');
    message += tr("\nShare touch, motion, battery and feedback with controller provider "
                                 "%1 during playback for the indicated devices.").arg(provider);
    prompt.ask(message, [this, rows](bool yes) {
      if (yes) startControllers(rows);
      else finish(false);
    });
  }

  bool endpoint(const QString &ep) const {
    return ep.isEmpty() || (StreamingQt::providerAddress(ep) &&
                            client.validEndpoint(ep) && client.savedPcs().contains(ep));
  }
  bool library(const QString &ep) const {
    return client.currentLibrary(ep) && (!sharedLibrary || sharedLibrary(ep));
  }
  void pcAction(const QString &action, const QJsonObject &body) {
    if (action == "setAutoDiscovery") {
      if (!keys(body, {"enabled"}) || !body["enabled"].isBool()) return finish(false);
      const bool enabled = body["enabled"].toBool();
      client.setAutoDiscovery(enabled);
      const auto saved = client.autoDiscovery();
      return finish(saved == enabled, {{"enabled", saved}});
    }
    const bool rename = action == "renamePc";
    const auto ep = body["ep"].toString();
    if (ep.isEmpty() || !endpoint(ep) ||
        !(rename ? keys(body, {"ep", "label"}) : keys(body, {"ep"}))) return finish(false);
    const auto name = body["label"].toString().trimmed();
    static const QRegularExpression unsafe(R"([\p{C}\p{Zl}\p{Zp}])");
    if (rename && (name.isEmpty() || name.size() > 64 || !name.isValidUtf16() ||
                   unsafe.match(name).hasMatch())) return finish(false);
    const auto before = client.savedPcs().value(ep);
    auto apply = [this, rename, ep, name, before](bool yes) {
      if (!available() || !endpoint(ep) || before != client.savedPcs().value(ep)) yes = false;
      if (yes) {
        if (rename) client.rememberPc(ep, name);
        else client.forgetPc(ep);
      }
      const auto list = client.savedPcs();
      const bool present = list.contains(ep);
      finish(yes && (rename ? present && list[ep] == name : !present),
             {{"ep", ep}, {"present", present}, {"label", list.value(ep).toString().left(128)}});
    };
    if (rename) return apply(true);
    prompt.ask(tr("Remove %1 from the list of saved PCs? Pairing will be kept.").arg(ep), apply);
  }
  void viewAction(const QString &action, const QJsonObject &body) {
    const auto ep = body["ep"].toString(), app = body["app"].toString();
    if (!endpoint(ep) || !library(ep)) return finish(false);
    const auto direct = client.directApp(), identity = client.libraryIdentity();
    const auto hidden = client.hiddenApps();
    const auto options = client.launchOptions();
    const bool enabled = body["enabled"].toBool(), hide = body["hidden"].toBool();
    bool ok;
    if (action == "setLaunchPreference") {
      if (!keys(body, {"ep", "enabled"}) || !body["enabled"].isBool() || !options.contains("always"))
        return finish(false);
      const auto state = options["state"].toString();
      if (enabled && state != "local" && state != "ready") return finish(false);
      ok = client.setLaunchPreference(enabled);
    } else {
      if (!body["app"].isString() || (!app.isEmpty() && !client.currentGame(ep, app)))
        return finish(false);
      if (action == "setDirect") {
        if (!keys(body, {"ep", "app"}) || hidden.contains(app)) return finish(false);
        client.setDirect(app);
        ok = client.directApp() == app;
      } else {
        if (!keys(body, {"ep", "app", "hidden"}) || !body["hidden"].isBool() || app.isEmpty() ||
            (hide && direct == app)) return finish(false);
        client.setHidden(app, hide);
        ok = client.hiddenApps().contains(app) == hide;
      }
    }
    finish(ok, {{"ep", ep}, {"identity", identity}, {"directApp", client.directApp()},
                {"hiddenApps", QJsonArray::fromStringList(client.hiddenApps())},
                {"always", client.launchOptions().value("always").toBool()}});
  }
  void profileResult(const QString &ep, const QString &app, bool ok) {
    if (!endpoint(ep) || (!app.isEmpty() && (!library(ep) || !client.currentGame(ep, app)))) return finish(false);
    finish(ok, {{"ep", ep}, {"app", app}, {"profile", client.streamProfile(ep)},
                {"overrides", client.gamePatch(ep, app)}});
  }
  void profile(const QString &action, const QJsonObject &body) {
    const bool save = action == "saveStream";
    const auto ep = body["ep"].toString(), app = body["app"].toString();
    if (!(save ? keys(body, {"ep", "app", "patch"}) : keys(body, {"ep", "app"})) ||
        !body["ep"].isString() || !body["app"].isString() || !endpoint(ep) ||
        (!app.isEmpty() && (!library(ep) || !client.currentGame(ep, app)))) return finish(false);
    if (action == "loadStream") return profileResult(ep, app, true);
    const auto patch = body["patch"].toObject();
    if (save ? !StreamingQt::StreamSettings::validPatch(patch) : app.isEmpty()) return finish(false);
    const auto identity = client.libraryIdentity();
    const auto before = client.streamProfile(ep), game = client.gamePatch(ep, app);
    // Keep stale-write and revocation checks across the queued commit, without
    // opening a permission dialog for ordinary profile changes.
    QTimer::singleShot(0, this, [this, ep, app, patch, identity, before, game] {
      if (!available() || !endpoint(ep) || (!app.isEmpty() && (!library(ep) || identity != client.libraryIdentity() ||
          !client.currentGame(ep, app)))) return finish(false);
      if (before != client.streamProfile(ep) || game != client.gamePatch(ep, app))
        return profileResult(ep, app, false);
      profileResult(ep, app, client.saveStreamPatch(ep, patch, app));
    });
  }

public:
  LauncherBroker(Client &c, Isolated::Confirmation &confirmation, Send reply,
                 std::function<bool()> allowed, std::function<bool(const QString &)> shared = {})
      : client(c), prompt(confirmation), send(std::move(reply)), active(std::move(allowed)),
        sharedLibrary(std::move(shared)),
        controllerChanges(c.observeControllers([this] { invalidateControllers(); })) {
    deadline.setSingleShot(true);
    connect(&deadline, &QTimer::timeout, this, [this] { failed = true; controllers.kill(); });
    controllers.setStandardErrorFile(QProcess::nullDevice());
    connect(&controllers, &QProcess::readyReadStandardOutput, this, [this] {
      if (controllers.bytesAvailable() > 8192) { failed = true; controllers.kill(); }
    });
    connect(&controllers, &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) {
      listResult(code == 0 && status == QProcess::NormalExit);
    });
    connect(&controllers, &QProcess::errorOccurred, this, [this](auto error) {
      if (error == QProcess::FailedToStart) {
        deadline.stop();
        watching = false;
        finish(false);
      }
    });
  }
  ~LauncherBroker() override {
    revoke();
    controllers.disconnect(this);
    if (controllers.state() != QProcess::NotRunning) controllers.waitForFinished(500);
  }
  void revoke() {
    revoked = true;
    watching = invalidated = false;
    deadline.stop();
    if (!pending.isEmpty()) prompt.dismiss();
    pending = {};
    handles.clear();
    snapshot = {};
    expected = {};
    provider.clear();
    if (controllers.state() != QProcess::NotRunning) controllers.kill();
  }
  bool busy() const { return !pending.isEmpty(); }

  void handle(const QJsonObject &request) {
    const auto action = request["action"].toString();
    const int seq = request["seq"].toInt();
    if (!period.isValid() || period.elapsed() >= 1000) { period.start(); requests = 0; }
    if (request["op"] != "launcher.action/1" || !keys(request, {"op", "action", "body", "seq"}) ||
        !request["body"].isObject() || action.size() > 24 || seq <= lastSeq || ++requests > 12 ||
        busy() || prompt.busy() || !available() || (action != "loadStream" && !prompt.launcherActive()) ||
        QJsonDocument(request["body"].toObject()).toJson(QJsonDocument::Compact).size() > 8192)
      return send(response(seq, action.left(24), false));
    lastSeq = seq;
    const auto body = request["body"].toObject();
    pending = request;
    if (action == "controllers" && body.isEmpty()) {
      watching = invalidated = false;
      startControllers({});
    } else if (action == "saveControllers") {
      changeControllers(body);
    } else if (action == "wake" && keys(body, {"ep"})) {
      const auto ep = body["ep"].toString();
      if (ep.isEmpty() || !endpoint(ep) || !client.canWake(ep)) return finish(false);
      const auto mac = client.lastInfo(ep).value("mac").toString();
      prompt.ask(tr("Send a Wake-on-LAN packet for the saved PC at %1?").arg(ep), [this, ep, mac](bool yes) {
        finish(yes && available() && endpoint(ep) && client.canWake(ep) &&
               client.lastInfo(ep).value("mac").toString() == mac && client.wakePc(ep));
      });
    } else if (action == "renamePc" || action == "forgetPc" || action == "setAutoDiscovery") {
      pcAction(action, body);
    } else if (action == "setDirect" || action == "setHidden" || action == "setLaunchPreference") {
      viewAction(action, body);
    } else if (action == "loadStream" || action == "saveStream" || action == "clearGame") {
      profile(action, body);
    } else finish(false);
  }
};
