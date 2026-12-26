#pragma once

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
  Q_PROPERTY(bool sandboxedPlugins READ sandboxedPlugins WRITE setSandboxedPlugins NOTIFY sandboxedPluginsChanged)
  Q_PROPERTY(bool activePluginSandbox READ activePluginSandbox CONSTANT)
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
  explicit LauncherPreferences(QQmlEngine &engine, const QString &providerId = {})
      : engine(engine), providerId(providerId) {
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
  QVariantList languages() const {
    QVariantList list;
    for (const auto &entry : names)
      list.append(QVariantMap{{"key", entry.id},
                              {"label", QString::fromUtf8(entry.name)}});
    return list;
  }
  QString language() const {
    const auto id = settings.value("launcher/v1/language", "auto").toString();
    return knownLanguage(id) ? id : QStringLiteral("auto");
  }
  void setLanguage(const QString &id) {
    if (!knownLanguage(id) || language() == id)
      return;
    settings.setValue("launcher/v1/language", id);
    applyLanguage();
    emit languageChanged();
  }
  QString displayMode() const {
    const auto mode = settings.value("launcher/v1/displayMode").toString();
    return validMode(mode) ? mode : QStringLiteral("windowed");
  }
  void setDisplayMode(const QString &mode) {
    if (!validMode(mode) || displayMode() == mode)
      return;
    settings.setValue("launcher/v1/displayMode", mode);
    emit displayModeChanged();
  }
  bool testMode() const { return settings.value("launcher/v1/testMode", false).toBool(); }
  bool sandboxedPlugins() const {
    return settings.value("launcher/v1/sandboxedPlugins", true).toString() != "false";
  }
  bool activePluginSandbox() const { return qgetenv("M7_PLUGIN_SANDBOX") == "on"; }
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
  void setSandboxedPlugins(bool enabled) {
    if (enabled == sandboxedPlugins()) return;
    settings.setValue("launcher/v1/sandboxedPlugins", enabled);
    settings.sync();
    emit sandboxedPluginsChanged();
  }
  void setTestMode(bool enabled) {
    if (enabled == testMode()) return;
    settings.setValue("launcher/v1/testMode", enabled);
    emit testModeChanged();
  }
  bool controllerFullscreen() const {
    return settings.value("launcher/v1/controllerFullscreen", true).toBool();
  }
  void setControllerFullscreen(bool enabled) {
    if (enabled == controllerFullscreen())
      return;
    settings.setValue("launcher/v1/controllerFullscreen", enabled);
    emit controllerFullscreenChanged();
  }

  static QString systemLanguage(const QStringList &preferred) {
    for (const auto &tag : preferred) {
      const QLocale locale(tag);
      const auto base = tag.section('-', 0, 0).section('_', 0, 0).toLower();
      if (base == "zh")
        return locale.script() == QLocale::TraditionalHanScript ? "zh_TW"
                                                                : "zh_CN";
      if (base == "pt")
        return locale.territory() == QLocale::Brazil ? "pt_BR" : "pt";
      if (base == "nb" || base == "no")
        return "nb_NO";
      if (base != "auto" && knownLanguage(base))
        return base;
    }
    return "en";
  }
signals:
  void refreshRatesChanged();
  void languageChanged();
  void testModeChanged();
  void sandboxedPluginsChanged();
  void pluginGpuChanged();
  void pluginGuestAdminChanged();
  void displayModeChanged();
  void controllerFullscreenChanged();

private:
  static constexpr struct {
    const char *id;
    const char *name;
  } names[] = {{"de", "Deutsch"},
               {"en", "English"},
               {"fr", "Français"},
               {"zh_CN", "简体中文"},
               {"nb_NO", "Norwegian Bokmål"},
               {"ru", "русский"},
               {"es", "Español"},
               {"ja", "日本語"},
               {"vi", "Tiếng Việt"},
               {"th", "ภาษาไทย"},
               {"ko", "한국어"},
               {"hu", "Magyar"},
               {"nl", "Nederlands"},
               {"sv", "Svenska"},
               {"tr", "Türkçe"},
               {"uk", "Українська"},
               {"zh_TW", "繁體中文"},
               {"pt", "Português"},
               {"pt_BR", "Português do Brasil"},
               {"el", "Ελληνικά"},
               {"it", "Italiano"},
               {"hi", "हिंदी"},
               {"pl", "Język polski"},
               {"cs", "Čeština"},
               {"he", "עִבְרִית"},
               {"ckb", "کرمانجیی خواروو"},
               {"lt", "Lietuvių kalba"},
               {"et", "Eesti"},
               {"bg", "Български"},
               {"eo", "Esperanto"},
               {"ta", "தமிழ்"}};
  static bool knownLanguage(const QString &id) {
    if (id == "auto")
      return true;
    for (const auto &entry : names)
      if (id == QLatin1String(entry.id))
        return true;
    return false;
  }
  static bool validMode(const QString &mode) {
    return mode == "windowed" || mode == "maximized" || mode == "fullscreen";
  }
  void applyLanguage() {
    const auto saved = language();
    const auto id = saved == "auto"
                        ? systemLanguage(QLocale::system().uiLanguages())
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
  QSettings settings;
  QJsonObject catalogs;
  std::unique_ptr<LauncherCatalog> translator;
};
