import QtQuick

ListModel {
    // Reading missing roles on get(i) can break Qt's running-status binding.
    property bool hasMetadata: false
    function indexOfApp(id) {
        for (let i = 0; i < count; ++i)
            if (get(i).appid === id) return i;
        return -1;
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
