import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "ConsoleStyle.js" as Style

Item {
    id: page
    // Isolate the foreground from the shader-backed artwork on the OpenGL scene graph.
    clip: true
    required property GameList games
    required property GameList history
    required property string hostName
    required property string streamSummary
    required property bool reducedMotion
    required property string query
    property bool recentActive: false
    property alias allShelf: libraryRow.view
    property alias recentShelf: recentRow.view
    readonly property bool searching: !!query
    readonly property bool hasMultipleShelves: !searching && history.count > 0 && games.count > 1
    readonly property bool single: !hasMultipleShelves && (searching ? matches.count : games.count) === 1
    readonly property GameShelf activeShelf: searching ? resultRow.view :
        recentActive && hasMultipleShelves ? recentRow.view : libraryRow.view
    readonly property var selectedApp: activeShelf.currentApp()
    readonly property bool hasSelection: !!selectedApp.appid
    readonly property bool shelfFocused: allShelf.activeFocus || recentShelf.activeFocus || resultRow.view.activeFocus
    readonly property int gutter: Style.gutter(Window.window)
    readonly property int gap: Style.px(24, Window.window)
    readonly property bool compact: width < Style.px(1120, Window.window) || height < Style.px(500, Window.window)
    property string primaryOverride: ""
    readonly property string primaryVerb: primaryOverride ? primaryOverride : selectedApp.running ? qsTr("Resume") : qsTr("Play")
    signal playRequested(string id)
    signal detailsRequested(string id)
    signal selectionChanged(GameShelf view, bool pointer)
    signal focusSearch()
    signal focusNotice()
    signal clearSearch()

    // Search is a local projection of the visible, authenticated games. It
    // never changes either shelf's selection or exposes a hidden game.
    GameList { id: matches }
    function filterGames() {
        // Read query directly, as the searching binding may still hold the previous value here.
        if (!query) {
            matches.clear();
            return;
        }
        const terms = query.toLocaleLowerCase().split(/\s+/);
        const hitList = [];
        for (let i = 0; i < games.count; ++i) {
            const game = games.get(i);
            const alias = game.contributedTitle || "";
            const title = (game.name + " " + alias).toLocaleLowerCase();
            if (terms.every(term => title.includes(term)))
                hitList.push({appid: game.appid, name: game.name, hidden: game.hidden,
                              contributedTitle: alias, running: game.running, boxart: game.boxart});
        }
        const selected = resultRow.view.selectedAppId;
        matches.sync(hitList);
        resultRow.view.restoreSelection(matches.indexOfApp(selected) < 0 && hitList.length ? hitList[0].appid : selected);
    }
    onQueryChanged: filterGames()
    function updateArtwork(id, url) {
        const i = matches.indexOfApp(id);
        if (i >= 0) matches.setProperty(i, "boxart", url);
    }
    function focusContent() {
        if (activeShelf.count) activeShelf.forceActiveFocus();
        else focusSearch();
    }
    function choose(view, pointer) {
        if (view !== resultRow.view) recentActive = view === recentRow.view;
        if (pointer && !view.activeFocus) view.forceActiveFocus();
        selectionChanged(view, pointer);
    }

    Column {
        id: preview
        objectName: "gamePreview"
        visible: page.hasSelection
        anchors.verticalCenter: parent.verticalCenter
        x: page.single ? shelfRows.x + shelfRows.width + page.gutter : page.gutter
        width: Math.round(Math.max(Style.px(320, page.Window.window),
                                   (parent.width - 2 * page.gutter) * (page.single ? 0.41 : 0.27)))
        spacing: Style.px(page.compact ? 8 : 14, page.Window.window)
        GameCover {
            id: featured
            objectName: "gamePreviewArt"
            anchors.horizontalCenter: parent.horizontalCenter
            title: page.selectedApp.name || ""
            artwork: page.selectedApp.boxart || ""
            featured: true
            height: Math.max(0, Math.min(Math.floor(preview.width * 1.28),
                page.height - 2 * page.gap - summary.height - actions.height - 2 * preview.spacing))
            visible: !page.single && height > Style.px(96, page.Window.window)
        }
        Column {
            id: summary
            width: parent.width
            spacing: Style.px(page.compact ? 5 : 8, page.Window.window)
            ConsoleText {
                objectName: "selectedGameTitle"
                width: parent.width; role: "title"
                font.family: TsukiTheme.displayFace; font.weight: Font.Normal
                font.pixelSize: Style.typePx(page.single ? 38 : 28, page.Window.window)
                text: page.selectedApp.name || ""
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap; maximumLineCount: 2
                textFormat: Text.PlainText; elide: Text.ElideRight
                Accessible.role: Accessible.Heading
            }
            ConsoleText {
                objectName: "contributedGameTitle"
                width: parent.width; role: "secondary"
                visible: !!page.selectedApp.contributedTitle
                textFormat: Text.PlainText; elide: Text.ElideRight
                horizontalAlignment: Text.AlignHCenter
                text: visible ? qsTr("Plugin alias: %1").arg(page.selectedApp.contributedTitle) : ""
            }
            ConsoleText {
                objectName: "selectedGameContext"
                width: Math.min(implicitWidth, parent.width)
                anchors.horizontalCenter: parent.horizontalCenter
                role: "secondary"; textFormat: Text.PlainText; elide: Text.ElideRight
                horizontalAlignment: Text.AlignHCenter
                color: page.selectedApp.running ? TsukiTheme.success : TsukiTheme.muted
                text: page.selectedApp.running ? qsTr("Running on %1").arg(page.hostName) : page.hostName
            }
            ConsoleText {
                objectName: "gameStreamSummary"
                width: parent.width; role: "caption"; textFormat: Text.PlainText
                text: page.streamSummary
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
            }
        }
        RowLayout {
            id: actions
            width: parent.width
            spacing: Style.px(12, page.Window.window)
            ConsoleButton {
                objectName: "libraryPlay"
                Layout.fillWidth: true
                Layout.preferredHeight: Style.px(58, page.Window.window)
                primary: true
                focusPolicy: Qt.NoFocus
                leftPadding: Style.px(10, page.Window.window)
                text: page.primaryVerb
                iconName: "play"
                onClicked: page.playRequested(page.selectedApp.appid)
            }
            ConsoleButton {
                objectName: "libraryDetails"
                Layout.fillWidth: true
                Layout.preferredHeight: Style.px(58, page.Window.window)
                focusPolicy: Qt.NoFocus
                leftPadding: Style.px(10, page.Window.window)
                text: qsTr("Details")
                iconName: "info"
                onClicked: page.detailsRequested(page.selectedApp.appid)
            }
        }
    }
    component ShelfRow: Column {
        id: row
        required property string label
        required property string viewName
        required property GameList source
        property alias view: list
        width: shelfRows.width
        spacing: Style.px(6, page.Window.window)
        RowLayout {
            id: heading
            visible: !page.single
            x: list.inset
            width: parent.width - 2 * x
            height: Style.px(46, page.Window.window)
            spacing: Style.px(14, page.Window.window)
            ConsoleText {
                text: row.label
                font.family: TsukiTheme.displayFace; font.pixelSize: Style.typePx(22, page.Window.window)
                elide: Text.ElideRight
                Layout.maximumWidth: heading.width * 0.72
            }
            RailArrows {
                section: row.label
                view: list
                lastIndex: list.count - 1
                selectedIndex: list.currentIndex
                onStep: delta => list.step(delta)
            }
        }
        GameShelf {
            id: list
            objectName: row.viewName
            width: parent.width
            height: page.single ? shelfRows.singleHeight : fittedHeight(page.searching ? matches.count : page.games.count, Math.floor(Math.min(
                Style.px(page.hasMultipleShelves ? 325 : 440, page.Window.window),
                (shelfRows.availableHeight - (page.hasMultipleShelves ? shelfRows.spacing : 0)) /
                    (page.hasMultipleShelves ? 2 : 1) - heading.height - row.spacing)))
            model: row.source
            showCurrent: page.activeShelf === list
            reducedMotion: page.reducedMotion
            onActiveFocusChanged: if (activeFocus) page.choose(list, false)
            onSelectionChanged: page.selectionChanged(list, false)
            onPointerSelected: page.choose(list, true)
            onPlayRequested: if (currentApp().appid) page.playRequested(currentApp().appid)
            onDetailsRequested: if (currentApp().appid) page.detailsRequested(currentApp().appid)
            onMoveUp: {
                if (list === page.allShelf && page.hasMultipleShelves) page.recentShelf.forceActiveFocus();
                else page.focusSearch();
            }
            onMoveDown: if (list === page.recentShelf) page.allShelf.forceActiveFocus(); else page.focusNotice()
        }
    }
    Column {
        id: shelfRows
        objectName: "gameShelfScroll"
        visible: page.hasSelection
        readonly property int availableHeight: Math.max(0, page.height - 2 * page.gap)
        anchors.verticalCenter: parent.verticalCenter
        readonly property int inset: Style.px(8, page.Window.window)
        readonly property int singleHeight: Math.min(availableHeight, Style.px(590, page.Window.window),
            Math.floor((page.width - preview.width - 3 * page.gutter - 2 * shelfRows.inset) / Style.coverRatio) + 2 * shelfRows.inset)
        x: page.single ? Math.round((parent.width - width - page.gutter - preview.width) / 2) :
                         2 * page.gutter + preview.width
        width: page.single ? Math.ceil((singleHeight - 2 * shelfRows.inset) * Style.coverRatio) + 2 * shelfRows.inset :
                             parent.width - 3 * page.gutter - preview.width
        spacing: Style.px(page.compact ? 12 : 22, page.Window.window)
        ShelfRow {
            id: recentRow
            viewName: "recentShelf"
            label: qsTr("Recently played")
            source: page.history
            visible: page.hasMultipleShelves
        }
        ShelfRow {
            id: libraryRow
            viewName: "allGamesShelf"
            label: qsTr("All games · %1").arg(page.games.count)
            source: page.games
            visible: !page.searching
        }
        ShelfRow {
            id: resultRow
            viewName: "matchingGamesShelf"
            label: qsTr("Search results · %1").arg(matches.count)
            source: matches
            visible: page.searching
        }
    }
    Column {
        objectName: "noMatchingGames"
        visible: page.searching && !matches.count
        anchors.centerIn: parent
        width: parent.width - 2 * page.gutter
        spacing: page.gap
        MaterialIcon {
            anchors.horizontalCenter: parent.horizontalCenter
            name: "search"; size: Style.px(56, page.Window.window); color: TsukiTheme.caption
        }
        ConsoleText {
            width: parent.width
            role: "title"
            text: qsTr("No games match “%1”").arg(page.query)
            textFormat: Text.PlainText; wrapMode: Text.Wrap
            maximumLineCount: 2; elide: Text.ElideRight
            horizontalAlignment: Text.AlignHCenter
        }
        ConsoleButton {
            anchors.horizontalCenter: parent.horizontalCenter
            objectName: "clearGameSearch"
            text: qsTr("Clear search")
            focusPolicy: Qt.NoFocus
            onClicked: page.clearSearch()
        }
    }
}
