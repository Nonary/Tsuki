#pragma once
#include "clientbridge.h"
#include "confirmation.h"
#include "streamcontrols.h"

namespace Isolated {

// The two native windows outlive the client. No part of this capability
// belongs to a replaceable scene, even when it supplies the launcher.
inline void installViewer(Client &c, Confirmation &streamPrompt, StreamControls &streamControls) {
  c.installViewerHost({
      [&streamPrompt](const QString &text, StreamingQt::ViewerHost::Decision reply) {
        streamPrompt.askViewer(text, std::move(reply));
      },
      [&streamPrompt, &streamControls] {
        streamControls.dismiss();
        streamPrompt.dismiss();
      },
      [&c](const QString &endpoint, const QString &app, const QJsonObject &patch) {
        const auto settings = StreamingQt::StreamSettings::merged(c.gamePatch(endpoint, app), patch);
        return c.saveStreamPatch(endpoint, settings, app);
      }, true,
      [&streamControls](QList<StreamingQt::ViewerControl> rows, StreamingQt::ViewerHost::Selection reply) {
        streamControls.choose(std::move(rows), std::move(reply));
      },
      [&c](const QString &endpoint, const QString &app) -> QString {
        if (!c.currentGame(endpoint, app)) return {};
        const auto effective = StreamingQt::StreamSettings::merged(c.streamProfile(endpoint),
                                                                  c.gamePatch(endpoint, app));
        return effective.value("vrr").toString();
      }});
}
} // namespace Isolated
