#pragma once

#include "backendpath.h"
#include "pluginupdates.h"
#include "launcherdefaults.h"
#include "displayrates.h"

#include "../../sdk/client/qt/pluginsandbox.h"
#include <QCoreApplication>
#include <QDir>
#include <QRegularExpression>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QGuiApplication>
#include <QScreen>
#include <QQmlEngine>
#include <QSettings>
#include <QTranslator>
#include <QUuid>
#include <QVariant>
#include <memory>
#include <optional>

class LauncherCatalog final : public QTranslator {
public:
  explicit LauncherCatalog(QJsonObject messages)
      : messages(std::move(messages)) {}
  bool isEmpty() const override { return messages.isEmpty(); }
  QString translate(const char *, const char *source, const char *comment,
                    int n) const override {
    // Only exact, unambiguous, non-plural launcher strings are imported.
    if (n >= 0 || (comment && *comment))
      return {};
    return messages.value(QString::fromUtf8(source)).toString();
  }

private:
  const QJsonObject messages;
};

class LauncherPreferences final : public QObject {
  Q_OBJECT
  Q_PROPERTY(QString uiProviderId READ uiProviderId CONSTANT)
  Q_PROPERTY(bool restrictedScene READ restrictedScene CONSTANT)
  Q_PROPERTY(
      QString language READ language WRITE setLanguage NOTIFY languageChanged)
  Q_PROPERTY(bool testMode READ testMode WRITE setTestMode NOTIFY testModeChanged)
  Q_PROPERTY(bool sandboxCorePlugins READ sandboxCorePlugins WRITE setSandboxCorePlugins NOTIFY sandboxCorePluginsChanged)
  Q_PROPERTY(bool activeCoreSandbox READ activeCoreSandbox CONSTANT)
  Q_PROPERTY(bool automaticPluginUpdates READ automaticPluginUpdates WRITE setAutomaticPluginUpdates NOTIFY automaticPluginUpdatesChanged)
  Q_PROPERTY(bool pluginGuestAdmin READ pluginGuestAdmin WRITE setPluginGuestAdmin NOTIFY pluginGuestAdminChanged)
  Q_PROPERTY(QStringList pluginGpus READ pluginGpus CONSTANT)
  Q_PROPERTY(QString pluginGpu READ pluginGpu WRITE setPluginGpu NOTIFY pluginGpuChanged)
  Q_PROPERTY(QString drawGpu READ drawGpu WRITE setDrawGpu NOTIFY drawGpuChanged)
  Q_PROPERTY(QString drawResourceOwner READ drawResourceOwner NOTIFY drawResourcesChanged)
  Q_PROPERTY(QVariantList refreshRates READ refreshRates NOTIFY refreshRatesChanged)
  Q_PROPERTY(QVariantList languages READ languages CONSTANT)
  Q_PROPERTY(QString displayMode READ displayMode WRITE setDisplayMode NOTIFY
                 displayModeChanged)
  Q_PROPERTY(bool controllerFullscreen READ controllerFullscreen WRITE
                 setControllerFullscreen NOTIFY controllerFullscreenChanged)
public:
  explicit LauncherPreferences(QQmlEngine &engine, const QString &providerId = {},
                               LauncherDefaults defaults = LauncherDefaults::load(),
                               bool isolated = false)
      : engine(engine), providerId(providerId), defaults(std::move(defaults)), isolated(isolated) {
    // Qt.application.screens exposes QQuickScreenInfo, which has dimensions
    // but no refreshRate. Use the actual QScreen modes, including hotplug.
    auto watch = [this](QScreen *screen) {
      connect(screen, &QScreen::refreshRateChanged, this, &LauncherPreferences::refreshRatesChanged);
    };
    for (auto screen : QGuiApplication::screens()) watch(screen);
    connect(qGuiApp, &QGuiApplication::screenAdded, this, [this, watch](QScreen *s) { watch(s); emit refreshRatesChanged(); });
    connect(qGuiApp, &QGuiApplication::screenRemoved, this, &LauncherPreferences::refreshRatesChanged);
    QFile file(":/launcher-languages.json");
    if (file.open(QIODevice::ReadOnly))
      catalogs = QJsonDocument::fromJson(file.readAll()).object();
    applyLanguage();
  }
  ~LauncherPreferences() override {
    if (translator)
      QCoreApplication::removeTranslator(translator.get());
  }

  QString uiProviderId() const { return providerId; }
  bool restrictedScene() const { return isolated; }
  QVariantList refreshRates() const {
    return sceneRates ? *sceneRates : launcherDisplayRates();
  }
  void setSceneRates(const QVariantList &rates) {
    if (sceneRates && *sceneRates == rates) return;
    sceneRates = rates;
    emit refreshRatesChanged();
  }
  QVariantList languages() const { return defaults.languages; }
  QString language() const {
    const auto id = value("language", "auto").toString();
    return defaults.knownLanguage(id) ? id : QStringLiteral("auto");
  }
  void setLanguage(const QString &id) {
    if (!defaults.knownLanguage(id) || language() == id)
      return;
    set("language", id);
    applyLanguage();
    emit languageChanged();
  }
  QString displayMode() const {
    const auto mode = value("displayMode").toString();
    return LauncherDefaults::validMode(mode) ? mode : defaults.displayMode;
  }
  void setDisplayMode(const QString &mode) {
    if (!LauncherDefaults::validMode(mode) || displayMode() == mode)
      return;
    set("displayMode", mode);
    emit displayModeChanged();
  }
  bool testMode() const { return value("testMode", false).toBool(); }
  bool sandboxCorePlugins() const { return isolated || savedCoreSandbox(permissions); }
  bool activeCoreSandbox() const { return isolated || coreSandboxActive(); }
  void setSandboxCorePlugins(bool enabled) {
    if (isolated || sandboxCorePlugins() == enabled) return;
    permissions.setValue(coreSandboxKey, enabled);
    permissions.sync();
    emit sandboxCorePluginsChanged();
  }
  QStringList pluginGpus() const {
    if (isolated) return {};
    QStringList result;
#ifdef Q_OS_LINUX
    const QDir paths("/dev/dri/by-path");
    const QRegularExpression pci("^pci-([a-f0-9]{4}:[a-f0-9]{2}:[a-f0-9]{2}\\.[0-7])-render$");
    for (const auto &name : paths.entryList(QDir::System | QDir::Files, QDir::Name)) {
      auto match = pci.match(name);
      if (match.hasMatch()) result.append(match.captured(1));
    }
#endif
    return result;
  }
  QString pluginGpu() const { return isolated ? QString{} : permissions.text("launcher/v1/pluginGpu"); }
  QString drawGpu() const {
    if (isolated) return {};
    const auto saved = permissions.text("launcher/v1/drawGpu");
    return validDrawGpuAssignments(saved) ? saved : QString{};
  }
  void setDrawGpu(const QString &choice) {
    const auto saved = drawGpu();
    if (isolated || choice == saved || !validDrawGpuAssignments(choice)) return;
#if defined(Q_OS_WIN) || defined(Q_OS_MACOS)
    const QStringList devices{"hardware"};
#else
    const auto devices = pluginGpus();
#endif
    // Removing one grant must work even if a different device was unplugged.
    const auto existing = saved.split(',');
    for (const auto &entry : choice.split(',', Qt::SkipEmptyParts))
      if (!existing.contains(entry) && !devices.contains(entry.section('=', 1))) return;
    review.reset();
    const auto owner = drawResourceOwner();
    const bool revoke = !owner.isEmpty() && !sameDrawDevice(owner, saved, choice);
    if (revoke) permissions.remove(StreamingQt::DrawResources::key);
    permissions.setValue("launcher/v1/drawGpu", choice);
    permissions.sync();
    emit drawGpuChanged();
    if (revoke) emit drawResourcesChanged();
  }
  QString drawResourceOwner() const {
    if (isolated) return {};
    return StreamingQt::DrawResources::owner(permissions.text(StreamingQt::DrawResources::key));
  }
  Q_INVOKABLE QString prepareDrawResources(const QString &id, const QUrl &data, const QUrl &translator) {
    review.reset();
    if (isolated || !activeCoreSandbox()) return {};
    permissions.sync();
    const auto draw = drawGpu();
    const auto selection = StreamingQt::DrawResources::select(launcherBackendPath(), id, draw, data, translator);
    if (selection.isEmpty()) return {};
    review = FileReview{QUuid::createUuid().toString(), id, draw, selection, data, translator};
    return review->token;
  }
  Q_INVOKABLE void cancelDrawResources() { review.reset(); }
  Q_INVOKABLE bool saveDrawResources(const QString &token) {
    if (!review || isolated || !activeCoreSandbox()) return false;
    const auto approved = *review;
    review.reset();
    if (token != approved.token) return false;
    // Re-open after the user confirms. Any file or grant change invalidates
    // this review. The runtime also checks the snapshots on every launch.
    permissions.sync();
    const auto draw = drawGpu();
    if (!sameDrawDevice(approved.id, approved.draw, draw) ||
        approved.selection != StreamingQt::DrawResources::select(
            launcherBackendPath(), approved.id, draw, approved.data, approved.translator))
      return false;
    permissions.setValue(StreamingQt::DrawResources::key, approved.selection);
    permissions.sync();
    if (permissions.text(StreamingQt::DrawResources::key) != approved.selection) return false;
    emit drawResourcesChanged();
    return true;
  }
  Q_INVOKABLE bool forgetDrawResources() {
    if (isolated) return false;
    review.reset();
    permissions.remove(StreamingQt::DrawResources::key);
    permissions.sync();
    if (permissions.status() != QSettings::NoError) return false;
    emit drawResourcesChanged();
    return true;
  }
  Q_INVOKABLE QString pluginGpuLabel(const QString &pci) const {
#ifdef Q_OS_LINUX
    if (pluginGpus().contains(pci)) {
      QFile vendor("/sys/bus/pci/devices/" + pci + "/vendor");
      if (vendor.open(QIODevice::ReadOnly)) {
        const auto id = vendor.read(16).trimmed();
        if (id == "0x8086") return "Intel · " + pci;
        if (id == "0x10de") return "NVIDIA · " + pci;
        if (id == "0x1002") return "AMD · " + pci;
      }
    }
#endif
    return pci;
  }
  void setPluginGpu(const QString &pci) {
    if (isolated || pci == pluginGpu() || (!pci.isEmpty() && !pluginGpus().contains(pci))) return;
    permissions.setValue("launcher/v1/pluginGpu", pci);
    permissions.sync();
    emit pluginGpuChanged();
  }
  bool automaticPluginUpdates() const {
    return !isolated && settings.value(PluginUpdates::enabledKey, true).toBool();
  }
  void setAutomaticPluginUpdates(bool value) {
    if (isolated || value == automaticPluginUpdates()) return;
    settings.setValue(PluginUpdates::enabledKey, value);
    if (value) settings.remove(PluginUpdates::checkedKey);
    settings.sync();
    emit automaticPluginUpdatesChanged();
  }
  bool pluginGuestAdmin() const { return !isolated && savedPluginGuestAdmin(permissions); }
  void setPluginGuestAdmin(bool value) {
    if (isolated || value == pluginGuestAdmin()) return;
    permissions.setValue(pluginGuestAdminKey, value);
    permissions.sync();
    emit pluginGuestAdminChanged();
  }
  void setTestMode(bool enabled) {
    if (enabled == testMode()) return;
    set("testMode", enabled);
    emit testModeChanged();
  }
  bool controllerFullscreen() const {
    return value("controllerFullscreen", defaults.controllerFullscreen).toBool();
  }
  void setControllerFullscreen(bool enabled) {
    if (enabled == controllerFullscreen())
      return;
    set("controllerFullscreen", enabled);
    emit controllerFullscreenChanged();
  }

  static QString systemLanguage(const QStringList &preferred,
                                const LauncherDefaults &defaults = LauncherDefaults::load()) {
    for (const auto &tag : preferred) {
      const QLocale locale(tag);
      const auto base = tag.section('-', 0, 0).section('_', 0, 0).toLower();
      auto id = base;
      if (base == "zh")
        id = locale.script() == QLocale::TraditionalHanScript ? "zh_TW" : "zh_CN";
      if (base == "pt")
        id = locale.territory() == QLocale::Brazil ? "pt_BR" : "pt";
      if (base == "nb" || base == "no")
        id = "nb_NO";
      if (id != "auto" && defaults.knownLanguage(id))
        return id;
    }
    return "en";
  }
signals:
  void refreshRatesChanged();
  void languageChanged();
  void testModeChanged();
  void sandboxCorePluginsChanged();
  void pluginGpuChanged();
  void drawGpuChanged();
  void drawResourcesChanged();
  void automaticPluginUpdatesChanged();
  void pluginGuestAdminChanged();
  void displayModeChanged();
  void controllerFullscreenChanged();

private:
  struct FileReview {
    QString token, id, draw, selection;
    QUrl data, translator;
  };
  std::optional<FileReview> review;
  static bool sameDrawDevice(const QString &id, const QString &before, const QString &after) {
    const auto grants = after.split(',');
    for (const auto &entry : before.split(','))
      if (entry.startsWith(id + "=")) return grants.contains(entry);
    return false;
  }
  // Scene preferences live in memory. The trusted host persists only
  // allowlisted presentation fields for the active launcher, never testMode.
  QVariant value(const QString &name, const QVariant &fallback = {}) const {
    return isolated ? sceneData.value(name, fallback) : settings.value("launcher/v1/" + name, fallback);
  }
  void set(const QString &name, const QVariant &value) {
    if (isolated) sceneData.insert(name, value);
    else settings.setValue("launcher/v1/" + name, value);
  }
  void applyLanguage() {
    const auto saved = language();
    const auto id = saved == "auto"
                        ? systemLanguage(QLocale::system().uiLanguages(), defaults)
                        : saved;
    if (translator)
      QCoreApplication::removeTranslator(translator.get());
    translator =
        std::make_unique<LauncherCatalog>(catalogs.value(id).toObject());
    if (!translator->isEmpty())
      QCoreApplication::installTranslator(translator.get());
    engine.retranslate();
  }
  QQmlEngine &engine;
  const QString providerId;
  const LauncherDefaults defaults;
  const bool isolated;
  QVariantMap sceneData;
  QSettings settings;
  StreamingQt::PermissionSettings permissions;
  QJsonObject catalogs;
  std::optional<QVariantList> sceneRates;
  std::unique_ptr<LauncherCatalog> translator;
};
