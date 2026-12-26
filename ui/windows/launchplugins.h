#pragma once
#include <QLockFile>
#include <QVariantMap>
#include <memory>

// The package selects the trusted launcher adapter alongside its backend.
#if !defined(TSUKI_NO_LAUNCH_PLUGIN) && __has_include("plugins/multiseat.h")
#include "plugins/multiseat.h"
using LaunchPlugin = Multiseat;
inline constexpr bool acceptsLaunchRows = true;
#else
inline constexpr bool acceptsLaunchRows = false;
struct LaunchPlugin {
  template <class Rows, class Split> bool parse(Rows &, Split) { return true; }
  template <class Library> QVariantMap options(const Library &) const {
    return {};
  }
  template <class Library> bool setPreference(const Library &, bool) const {
    return false;
  }
  bool prepare(const QString &, const QStringList &, bool &,
               std::unique_ptr<QLockFile> &) const {
    return true;
  }
};
#endif
