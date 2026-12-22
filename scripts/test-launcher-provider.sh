#!/usr/bin/env bash
# Exercise the real launcher host, with only packaged providers in a private tree.
set -euo pipefail
examples=$(cd "$(dirname "$0")/../examples/providers" && pwd)
host=$(realpath "${1:?usage: test-launcher-provider.sh /path/to/built/Moonlight7 [path/to/moonlight-7]}")
backend=$(realpath -m "${2:-$(dirname "$host")/moonlight-7}")
if [[ $# -gt 1 && ! -x $backend ]]; then echo "Missing backend: $backend" >&2; exit 1; fi
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
cp "$host" "$work/"
cp -r "$(dirname "$host")/core-plugins" "$work/"
export QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software
export HOME="$work/home" XDG_CONFIG_HOME="$work/config" XDG_DATA_HOME="$work/data" XDG_CACHE_HOME="$work/cache"
run() { "$work/Moonlight7" --smoke-test; }
reject() { if run; then echo 'Unexpected UI provider accepted' >&2; exit 1; fi; }
run
rm "$work/core-plugins/core.launcher-ui.rcc"
reject # No copy of the production scene is linked into the executable.
# The gallery imports Moonlight.Ui from the host with the stock scene absent.
"$(qmake6 -query QT_INSTALL_LIBEXECS)/rcc" --binary "$examples/gallery/scene.qrc" -o "$work/core-plugins/core.launcher-ui.gallery.rcc"
cp "$examples/gallery/launcher-ui.json" "$work/core-plugins/"
run
rm "$work/core-plugins/core.launcher-ui.gallery.rcc"
cat > "$work/Main.qml" <<'QML'
import QtQuick
Window {
    required property var cliRequest
    required property var launcherPreferences
    required property var launcherUpdates
    property bool sessionOwnsInput: false
    property bool gamepadConnected: false
    function smokeShelf() { return !!launcherPreferences && !!launcherUpdates && !!backend && !!discovery && !!artwork; }
}
QML
cd "$work"
printf '<RCC><qresource prefix="/"><file>Main.qml</file></qresource></RCC>\n' > test.qrc
"$(qmake6 -query QT_INSTALL_LIBEXECS)/rcc" --binary test.qrc -o core-plugins/core.launcher-ui.test.rcc
bind() { printf '{"id":"%s","name":"Test","contract":"%s"}\n' "$1" "$2" > core-plugins/launcher-ui.json; }
bind core.launcher-ui.test launcher-ui/1; run
bind core.launcher-ui.test launcher-ui/2; reject
bind ../core-plugins/core.launcher-ui.test launcher-ui/1; reject

# Use a real companion when one is supplied or installed alongside the host.
if [[ -x $backend ]]; then
    cp "$backend" moonlight-7
    touch portable.dat
    ./moonlight-7 plugins manage install moonlight:collection moonlight.shadow-lift >install.jsonl
    # The editor is also available with a broken launcher binding and no stock RCC.
    ./Moonlight7 --test-plugin-settings
    # Exercise the published example unchanged, including its own preference.
    "$(qmake6 -query QT_INSTALL_LIBEXECS)/rcc" --binary "$examples/launcher/scene.qrc" -o core-plugins/core.launcher-ui.settings.rcc
    cp "$examples/launcher/launcher-ui.json" core-plugins/
    python3 "$examples/settings.py" ./moonlight-7 core.launcher-ui.settings --set compact=true | grep -F 'compact=true'
    run
    rm core-plugins/core.launcher-ui.settings.rcc
    # This scene imports only host controls and knows no managed plugin ID
    # or setting key. It renders the portable contract, commits one edit, and
    # delegates to the built-in editor. The editor issues an independent read.
    cat > Main.qml <<'QML'
import QtQuick
import Moonlight.Ui 1.0 as Ui
Window {
    id: app
    width: 540; height: 420
    visible: true
    Ui.SettingsForm {
        id: form
        width: parent.width
        theme: Ui.Theme { accent: "#dc8cff"; radius: 0 }
    }
    required property var cliRequest
    required property var launcherPreferences
    required property var launcherUpdates
    property bool sessionOwnsInput: false
    property bool gamepadConnected: false
    property int step: 0
    property var plugin: null
    property string key: ""
    function markPhysicalInput(method) {}
    function routePadButton(family, button) { return 0; }
    Timer { interval: 10000; running: true; onTriggered: Qt.exit(8) }
    Component.onCompleted: backend.plugins.run("state", [])
    Connections {
        target: backend.plugins
        function onChanged() {
            const m = backend.plugins;
            if (m.busy) return;
            if (!m.ok) { Qt.exit(9); return; }
            const pages = m.settingsPages;
            const item = pages.find(p => !p.id.startsWith("core."));
            const own = pages.find(p => p.id === "core.launcher-ui.test");
            if (!item || !own || own.config.compact !== true) { Qt.exit(10); return; }
            if (app.step === 0) {
                app.plugin = item;
                const spec = item.settings.find(s => s.kind === "integer");
                app.key = spec.key;
                form.load(item);
                form.edit(app.key, 43);
                if (!form.canSave || !form.firstControl || form.firstControl.value !== 43) {
                    Qt.exit(13); return;
                }
                ++app.step;
                m.run("save-settings", [item.id, item.revision, JSON.stringify(form.overrides())]);
            } else if (item.id !== app.plugin.id || item.config[app.key] !== 43 ||
                       item.revision === app.plugin.revision) Qt.exit(11);
            else if (app.step === 1 && m.action === "save-settings") {
                ++app.step;
                m.showSettings(item.id);
            } else Qt.exit(app.step === 2 && m.action === "state" ? 0 : 12);
        }
    }
}
QML
    "$(qmake6 -query QT_INSTALL_LIBEXECS)/rcc" --binary test.qrc -o core-plugins/core.launcher-ui.test.rcc
    cat > core-plugins/launcher-ui.json <<'JSON'
{"id":"core.launcher-ui.test","name":"Test","contract":"launcher-ui/1","settings":[
  {"key":"compact","kind":"boolean","label":"Compact view","default":true}]}
JSON
    ./Moonlight7
    # Return to the shipped scene, removing every trace of the test binding.
    cp "$(dirname "$host")/core-plugins/"{launcher-ui.json,core.launcher-ui.rcc} core-plugins/
    rm core-plugins/core.launcher-ui.test.rcc
    run
    ./moonlight-7 plugins manage state | python3 -c '
import json, sys
state = json.loads(sys.stdin.readlines()[-1])["state"]
pages = {page["id"]: page for page in state["settings"]["pages"]}
assert pages["moonlight.shadow-lift"]["config"] == {"strength": 43}
assert "core.launcher-ui.test" not in pages
assert state["installed"][0]["enabled"] is False'
    echo 'Alternate launcher saved managed settings and opened the built-in editor.'
fi
