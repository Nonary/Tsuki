#pragma once

#include "../clientbridge.h"
#include "../confirmation.h"

namespace Isolated {

// Own the calibration state in Tsuki. The scene may select a paired endpoint,
// FPS, quality target and cell index. Proofs, commands, errors and profile
// writes never leave the trusted application.
class CalibrationHost final : public QObject {
  Client &client;
  StreamingQt::CalibrationBridge &wizard;
  Confirmation &prompt;
  std::function<void(const QJsonObject &)> send;
  std::function<bool()> allowed;
  QHash<QString, QString> paired;
  QString ep, identity, running;
  int generation = 0, fps = 0;
  bool asking = false, revoked = false;
  QElapsedTimer throttle;

  bool current() const {
    return !revoked && !ep.isEmpty() && paired.value(ep) == identity &&
           client.savedPcs().contains(ep) && wizard.endpoint() == ep;
  }
  void status(QString notice = {}) {
    if (revoked || !generation || asking) return;
    const bool active = current();
    const bool busy = active && wizard.busy();
    if (notice.isEmpty()) {
      if (!active && !ep.isEmpty()) notice = tr("Select the paired PC again.");
      else if (busy) {
        if (wizard.stopping()) notice = tr("Stopping the test…");
        else if (running == "bandwidth") notice = tr("Measuring bandwidth…");
        else if (running == "decoder") notice = tr("Measuring decoder service time…");
        else notice = tr("Verifying the selected profile…");
      } else if (active && wizard.resultsReady()) notice = tr("Select a measured cell to save.");
      else if (active && !running.isEmpty() && !wizard.bandwidthReady())
        notice = tr("The test stopped or expired. Run the bandwidth test again.");
    }
    send({{"op", "calibration.state/1"}, {"generation", generation},
          {"ep", ep}, {"busy", busy}, {"stopping", busy && wizard.stopping()},
          {"canProbe", active && wizard.canProbe()},
          {"bandwidthReady", active && wizard.bandwidthReady()},
          {"resultsReady", active && wizard.resultsReady()}, {"message", notice},
          {"budget", active ? QJsonObject::fromVariantMap(wizard.budget()) : QJsonObject{}},
          {"cells", active ? QJsonArray::fromVariantList(wizard.cells()) : QJsonArray{}}});
  }
  void cancel() {
    if (asking) prompt.dismiss();
    asking = false;
    running.clear();
  }
  void configure(const QJsonObject &m) {
    const int serial = m["generation"].toInt();
    if (serial <= generation) return;
    generation = serial;
    cancel();
    ep.clear();
    identity.clear();
    wizard.closeWizard();
    const auto candidate = m["ep"].toString();
    if (candidate.isEmpty()) return status();
    const int rate = m["fps"].toInt(), quality = m["quality"].toInt(-1);
    const auto id = paired.value(candidate);
    if (!allowed() || m.size() != 7 || id.isEmpty() || candidate.size() > 512 ||
        id != m["identity"].toString() || !client.savedPcs().contains(candidate) ||
        rate < 10 || rate > 500 || quality < 0 || quality > 3)
      return status(tr("Choose a saved, paired PC and a supported frame rate."));
    ep = candidate;
    identity = id;
    fps = rate;
    wizard.configure(ep, identity, fps, quality);
  }

public:
  CalibrationHost(Client &owner, Confirmation &dialog,
                  std::function<void(const QJsonObject &)> reply, std::function<bool()> active)
      : client(owner), wizard(*owner.calibration()), prompt(dialog),
        send(std::move(reply)), allowed(std::move(active)) {
    connect(&wizard, &StreamingQt::CalibrationBridge::changed, this, [this] { status(); });
    connect(&wizard, &StreamingQt::CalibrationBridge::profileApplied, this, [this](const QString &endpoint) {
      if (!current() || ep != endpoint) return;
      running.clear();
      status(tr("PyroWave profile saved."));
      send({{"op", "calibration.saved/1"}, {"generation", generation}, {"ep", ep},
            {"profile", client.streamProfile(ep)}});
    });
  }
  void availability(const QString &endpoint, const QString &state, const QString &id) {
    if (revoked) return;
    if (state == "paired" && !id.isEmpty() && id.size() <= 512) paired.insert(endpoint, id);
    else paired.remove(endpoint);
    if (!ep.isEmpty() && ep == endpoint && !current()) {
      cancel();
      wizard.closeWizard();
      status();
    }
  }
  void revoke() {
    if (revoked) return;
    revoked = true;
    cancel();
    if (!ep.isEmpty()) wizard.closeWizard();
    paired.clear();
  }
  void handle(const QJsonObject &m) {
    if (revoked || m["op"] != "calibration/1") return;
    const auto command = m["command"].toString();
    if (command == "configure") return configure(m);
    if (generation <= 0 || m["generation"].toInt() != generation) return;
    if (command == "stop") {
      cancel();
      wizard.stop();
      return status(tr("Test stopped."));
    }
    if (!current() || asking || prompt.busy() || !allowed() || wizard.busy())
      return status(tr("Calibration is unavailable."));
    if (command == "back") {
      running.clear();
      wizard.back();
      return;
    }
    if (throttle.isValid() && throttle.elapsed() < 100) return status(tr("Please try again."));
    const auto cell = m["index"].toInt(-1);
    const auto profile = wizard.measuredProfile(cell);
    QString question;
    if (command == "bandwidth" && m.size() == 3 && wizard.canProbe()) {
      question = tr("Run a high-bandwidth network test with the paired PC at %1 at %2 FPS? "
                    "The test can use most of your network capacity.").arg(ep).arg(fps);
    } else if (command == "decoder" && m.size() == 3 && wizard.bandwidthReady()) {
      question = tr("Benchmark local graphics decoding for %1 at %2 FPS? "
                    "This may temporarily slow down other applications.").arg(ep).arg(fps);
    } else if (command == "apply" && m.size() == 4 && !profile.isEmpty()) {
      question = tr("Verify the paired PC at %1 and save this video profile?\n"
                    "%2 × %3 at %4 FPS, %5, HDR %6, %7 kbps at %8 Mbps packet pace.")
                     .arg(ep).arg(profile["width"].toInt()).arg(profile["height"].toInt()).arg(fps)
                     .arg(profile["codec"].toString(), profile["hdr"].toBool() ? tr("on") : tr("off"))
                     .arg(profile["kbps"].toInt()).arg(profile["pace"].toInt());
    } else return status(tr("The selected measurement is unavailable."));
    asking = true;
    throttle.start();
    const auto before = client.streamProfile(ep);
    prompt.ask(question, [this, command, profile, before, cell, serial = generation](bool yes) {
      asking = false;
      if (!yes || !current() || !allowed() || serial != generation || wizard.busy())
        return status(tr("Calibration request declined."));
      running = command;
      const bool started = command == "bandwidth" ? wizard.testBandwidth() :
                           command == "decoder" ? wizard.testDecoder() :
                           before == client.streamProfile(ep) && wizard.measuredProfile(cell) == profile &&
                           wizard.apply(cell);
      if (!started) {
        running.clear();
        status(tr("The measurement was no longer current."));
      }
    });
  }
};
} // namespace Isolated
