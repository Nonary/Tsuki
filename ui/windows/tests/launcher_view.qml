import QtQuick

// The test resource includes the real stock GameList.qml. A selection is
// sent only if the scene itself received and applied the expected view.
Window {
    id: scene
    required property var cliRequest
    required property var launcherPreferences
    required property var launcherUpdates
    visible: true
    width: 1280
    height: 720
    readonly property string ep: "demo:7"
    property bool refresh: false
    GameList { id: shelf }
    Connections {
        target: backend
        function onSnapshot(name, games, selected) {
            const ids = rows => rows.map(game => game.appid).join(",");
            if (name !== "Room" || backend.libraryIdentity() !== "61" ||
                ids(games) !== "u,42,43,44,45" || games[1].name !== "Co-op: Maze" ||
                !games[3].running || games[0].libraryView || games[4].libraryView) return;
            const all = shelf.project(games, ["42"], "", true);
            if (ids(all) !== ids(games) || all.some(game => game.contributedTitle)) return;
            const shown = shelf.project(games, [], "", false);
            shelf.sync(shown);
            if (scene.refresh) {
                if (selected === "42" && ids(shown) === ids(games) &&
                    !games.some(game => game.libraryView) && !shelf.get(1).contributedTitle)
                    backend.selectApp("u");
            } else if (ids(shown) === "42,u,44,45" && shelf.get(0).contributedTitle === "Maze" &&
                       shelf.get(0).name === "Co-op: Maze" &&
                       ids(shelf.project(games, ["42"], "", false)) === "u,44,45" &&
                       ids(shelf.project(games, [], "43", false)) === "42,u,43,44,45" &&
                       ids(shelf.project([games[2]], [], "", false)) === "43")
                backend.selectApp(shelf.get(0).appid);
        }
    }
    function routePadButton(family, action) {
        if (action === "library") backend.run("ui-library-v3", ep, []);
        if (action === "stream")
            backend.run("stream", ep, [shelf.get(0).appid, "--launch", "--mode=1920x1080x90", "--bitrate=20000"]);
        if (action === "refresh") {
            refresh = true;
            backend.run("refresh-library", ep, []);
        }
        return 0;
    }
}
