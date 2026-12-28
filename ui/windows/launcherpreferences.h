#pragma once

#include "launcherdefaults.h"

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
#include <QVariant>
#include <memory>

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
  Q_PROPERTY(
      QString language READ language WRITE setLanguage NOTIFY languageChanged)
  Q_PROPERTY(bool testMode READ testMode WRITE setTestMode NOTIFY testModeChanged)
  Q_PROPERTY(bool sandboxCorePlugins READ sandboxCorePlugins WRITE setSandboxCorePlugins NOTIFY sandboxCorePluginsChanged)
  Q_PROPERTY(bool activeCoreSandbox READ activeCoreSandbox CONSTANT)
  Q_PROPERTY(bool pluginGuestAdmin READ pluginGuestAdmin WRITE setPluginGuestAdmin NOTIFY pluginGuestAdminChanged)
  Q_PROPERTY(QStringList pluginGpus READ pluginGpus CONSTANT)
  Q_PROPERTY(QString pluginGpu READ pluginGpu WRITE setPluginGpu NOTIFY pluginGpuChanged)
  Q_PROPERTY(QVariantList refreshRates READ refreshRates NOTIFY refreshRatesChanged)
  Q_PROPERTY(QVariantList languages READ languages CONSTANT)
  Q_PROPERTY(QString displayMode READ displayMode WRITE setDisplayMode NOTIFY
                 displayModeChanged)
  Q_PROPERTY(bool controllerFullscreen READ controllerFullscreen WRITE
                 setControllerFullscreen NOTIFY controllerFullscreenChanged)
public:
  explicit LauncherPreferences(QQmlEngine &engine, const QString &providerId = {},
                               LauncherDefaults defaults = LauncherDefaults::load())
      : engine(engine), providerId(providerId), defaults(std::move(defaults)) {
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
  QVariantList refreshRates() const {
    QVariantList rates;
    for (auto screen : QGuiApplication::screens()) {
      const auto hz = qRound(screen->refreshRate());
      if (hz >= 10 && hz <= 9999 && !rates.contains(hz)) rates.append(hz);
    }
    return rates;
  }
  QVariantList languages() const { return defaults.languages; }
  QString language() const {
    const auto id = settings.value("launcher/v1/language", "auto").toString();
    return defaults.knownLanguage(id) ? id : QStringLiteral("auto");
  }
  void setLanguage(const QString &id) {
    if (!defaults.knownLanguage(id) || language() == id)
      return;
    settings.setValue("launcher/v1/language", id);
    applyLanguage();
    emit languageChanged();
  }
  QString displayMode() const {
    const auto mode = settings.value("launcher/v1/displayMode").toString();
    return LauncherDefaults::validMode(mode) ? mode : defaults.displayMode;
  }
  void setDisplayMode(const QString &mode) {
    if (!LauncherDefaults::validMode(mode) || displayMode() == mode)
      return;
    settings.setValue("launcher/v1/displayMode", mode);
    emit displayModeChanged();
  }
  bool testMode() const { return settings.value("launcher/v1/testMode", false).toBool(); }
  bool sandboxCorePlugins() const { return savedCoreSandbox(settings); }
  bool activeCoreSandbox() const { return coreSandboxActive(); }
  void setSandboxCorePlugins(bool enabled) {
    if (sandboxCorePlugins() == enabled) return;
    settings.setValue(coreSandboxKey, enabled);
    settings.sync();
    emit sandboxCorePluginsChanged();
  }
  QStringList pluginGpus() const {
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
  QString pluginGpu() const { return settings.value("launcher/v1/pluginGpu").toString(); }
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
    if (pci == pluginGpu() || (!pci.isEmpty() && !pluginGpus().contains(pci))) return;
    settings.setValue("launcher/v1/pluginGpu", pci);
    settings.sync();
    emit pluginGpuChanged();
  }
  bool pluginGuestAdmin() const { return settings.value("launcher/v1/pluginGuestAdmin", false).toBool(); }
  void setPluginGuestAdmin(bool value) {
    if (value == pluginGuestAdmin()) return;
    settings.setValue("launcher/v1/pluginGuestAdmin", value);
    settings.sync();
    emit pluginGuestAdminChanged();
  }
  void setTestMode(bool enabled) {
    if (enabled == testMode()) return;
    settings.setValue("launcher/v1/testMode", enabled);
    emit testModeChanged();
  }
  bool controllerFullscreen() const {
    return settings.value("launcher/v1/controllerFullscreen", defaults.controllerFullscreen).toBool();
  }
  void setControllerFullscreen(bool enabled) {
    if (enabled == controllerFullscreen())
      return;
    settings.setValue("launcher/v1/controllerFullscreen", enabled);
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
  void pluginGuestAdminChanged();
  void displayModeChanged();
  void controllerFullscreenChanged();

private:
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
  QSettings settings;
  QJsonObject catalogs;
  std::unique_ptr<LauncherCatalog> translator;
};
