#pragma once
#include "../isolated/workerbridge.h"

// Exercise the QML-visible methods and signals, not only the C++ endpoints.
// No companion or network is involved in this test.
inline bool testIsolatedWorkerBridge() {
  QList<QJsonObject> requests;
  Isolated::WorkerBridge bridge([&](QJsonObject request) { requests.append(request); });
  QQmlApplicationEngine engine;
  const QString ep = "192.0.2.1";
  const QJsonObject defaults{{"video", QJsonObject{{"fps", 120}}}, {"grayscale", true}};
  bridge.receive({{"op", "init"}, {"profiles", QJsonObject{{"", defaults}}},
                  {"savedPcs", QJsonObject{{ep, "Sample"}}}, {"savedHost", ep}});
  bridge.install(engine);
  engine.loadData(R"(
    import QtQml
    QtObject {
      id: root
      property string game: ""
      property string playing: ""
      property string cover: ""
      property int providers: 0
      property Connections checks: Connections {
        target: backend
        function onAvailability(ep, state, id) {
          if (state === "paired") backend.run("ui-library-v3", ep, [])
        }
        function onSnapshot(name, games, selected) {
          root.game = games.find(g => g.appid === selected).name
          artwork.reset(backend.savedHost(), backend.libraryIdentity())
        }
        function onDone(ok) {
          if (ok) backend.run("stream", backend.savedHost(), ["42", "--resume"])
        }
        function onStreamConnected() { root.playing = backend.libraryIdentity() }
      }
      property Connections art: Connections {
        target: artwork
        function onReady(id, url) { root.cover = url }
      }
      property Connections plugin: Connections {
        target: backend.plugins
        function onChanged() { root.providers = backend.plugins.providers.length }
      }
      property Connections disc: Connections {
        target: discovery
        function onCandidate(ep, name) { backend.checkAddress(ep) }
      }
      Component.onCompleted: {
        const ep = backend.savedHost()
        if (backend.savedPcs()[ep] !== "Sample" || backend.videoProfile(ep).fps !== 120 ||
            !backend.preference(ep, "grayscale") || !backend.validEndpoint(ep)) return
        backend.saveVideo(ep, {fps: 144})
        backend.plugins.run("save-settings", [])
        if (!backend.plugins.ok && backend.plugins.code === "read_only") discovery.scan()
      }
    }
  )");
  if (engine.rootObjects().isEmpty()) return false;
  auto *root = engine.rootObjects().first();
  bridge.receive({{"op", "candidate"}, {"ep", ep}, {"name", "Sample"}});
  bridge.receive({{"op", "availability"}, {"ep", ep}, {"state", "paired"}, {"identity", "100"}});
  const QJsonObject game{{"appid", "42"}, {"name", "Fixture game"}};
  bridge.receive({{"op", "snapshot"}, {"ep", ep}, {"selected", "42"}, {"games", QJsonArray{game}},
                  {"identity", "100"}, {"hiddenApps", QJsonArray{"22"}}});
  bridge.receive({{"op", "done"}, {"ok", true}});
  bridge.receive({{"op", "artwork"}, {"identity", "100"}, {"id", "42"}, {"url", "valid"}});
  bridge.receive({{"op", "artwork"}, {"identity", "101"}, {"id", "42"}, {"url", "stale"}});
  bridge.receive({{"op", "plugins"}, {"providers", QJsonArray{QJsonObject{{"id", "fixture"}}}}});
  bridge.receive({{"op", "streamConnected"}});
  return requests.size() == 4 && requests[0]["op"] == "scan" &&
         requests[1]["op"] == "check" && requests[1]["ep"] == ep &&
         requests[2]["cmd"] == "ui-library-v3" && requests[3]["cmd"] == "stream" &&
         requests[3]["args"].toArray() == QJsonArray{"42", "--resume"} &&
         root->property("game") == "Fixture game" && root->property("playing") == "100" &&
         root->property("cover") == "valid" && root->property("providers").toInt() == 1 &&
         bridge.hiddenApps() == QStringList{"22"} && bridge.videoProfile(ep)["fps"].toInt() == 144;
}
