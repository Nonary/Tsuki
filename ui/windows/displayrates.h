#pragma once

#include <QVariantList>
#ifdef QT_GUI_LIB
#include <QGuiApplication>
#include <QScreen>
#include <algorithm>
#endif

// Only rounded public rates enter the scene. No screen name, EDID, display
// handle, monitor geometry or device identifier crosses the launcher pipe.
inline QVariantList launcherDisplayRates() {
#ifdef QT_GUI_LIB
  QList<int> unique;
  if (qobject_cast<QGuiApplication *>(QCoreApplication::instance())) {
    for (auto *screen : QGuiApplication::screens()) {
      const int hz = qRound(screen->refreshRate());
      if (hz >= 10 && hz <= 9999 && !unique.contains(hz)) unique.append(hz);
    }
  }
  std::sort(unique.begin(), unique.end());
  QVariantList result;
  for (int hz : unique.mid(qMax(0, int(unique.size()) - 32))) result.append(hz);
  return result;
#else
  // Core-only clients retain the saved rate without a display service.
  return {};
#endif
}
