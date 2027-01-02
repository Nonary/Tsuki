#pragma once
#include "../../sdk/client/qt/coreupdates.h"
#include <utility>

namespace TsukiSetup {

// The process feed has its own schedule. A successful tick can return
// exactly the same module report as setup's preceding status request.
// Listen for completion even when reportChanged is not emitted.
template <typename Dispatch>
void watchGenerations(StreamingQt::CoreUpdates &updates, Dispatch dispatch) {
  QObject::connect(&updates, &StreamingQt::CoreUpdates::changed, &updates,
                   [&updates, dispatch, ticking = false]() mutable {
    const auto operation = updates.operation();
    if (!operation.isEmpty()) {
      ticking = operation == "tick";
      return;
    }
    if (!std::exchange(ticking, false) || !updates.error().isEmpty()) return;
    const auto report = updates.report();
    if (report.value("mode") == "install" && report.value("channel") == "pre-release" &&
        !qEnvironmentVariableIsSet("STREAMING_MODULES"))
      dispatch();
  });
}

} // namespace TsukiSetup
