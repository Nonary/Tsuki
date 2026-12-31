import QtQuick

ListModel {
    // Reading missing roles on get(i) can break Qt's running-status binding.
    property bool hasMetadata: false
    function indexOfApp(id) {
        for (let i = 0; i < count; ++i)
            if (get(i).appid === id) return i;
        return -1;
    }
    // Never rewrite the authenticated catalog. View All Apps recovers the
    // source order and names. A contributor cannot hide a direct target, a
    // running game or the entire otherwise-visible shelf.
    function project(catalog, hidden, directId, allApps, activeId = "") {
        const originals = [], display = [];
        let contributed = false;
        for (const source of catalog) {
            const userHidden = hidden.includes(source.appid);
            const running = source.running || source.appid === activeId;
            if (!allApps && userHidden && !running) continue;
            const row = Object.assign({}, source, {running, hidden: userHidden, contributedTitle: ""});
            delete row.libraryView;
            originals.push(row);
            const view = !allApps && source.libraryView;
            if (view) {
                contributed = true;
                if (!view.visible && !running && source.appid !== directId) continue;
                row.contributedTitle = view.alias || "";
            }
            display.push({row, order: view ? view.order : 0, index: originals.length});
        }
        if (!contributed || !display.length) return originals;
        return display.sort((a, b) => a.order - b.order || a.index - b.index).map(item => item.row);
    }
    function sync(games) {
        // Status changes must not replace cover delegates for the same IDs.
        if (count === games.length && games.every((game, i) => get(i).appid === game.appid)) {
            for (let i = 0; i < games.length; ++i) {
                // ListModel.set leaves omitted roles unchanged across snapshots.
                set(i, hasMetadata ? Object.assign({artworkRevision: "", fields: {}}, games[i]) : games[i]);
            }
        } else {
            clear();
            for (const game of games) append(game);
        }
        hasMetadata = games.some(game => game.artworkRevision || game.fields);
    }
}
