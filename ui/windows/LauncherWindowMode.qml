import QtQuick

QtObject {
    id: policy
    required property Window window
    required property var preferences
    property var modes: null
    property bool suspended: false
    property bool ready: false
    property bool controllerSeen: false
    // -1 follows startup policy; explicit fullscreen choices last this session.
    property int override: -1
    property bool applying: false
    property bool pending: false
    property int previousVisibility: Window.Hidden

    function start() {
        ready = true;
        apply();
    }
    function controllerConnected() {
        if (!controllerSeen) {
            controllerSeen = true;
            apply();
        }
    }
    function choose(mode) {
        override = mode === "fullscreen" ? 1 : 0;
        preferences.displayMode = mode;
        apply();
    }
    function toggle() {
        override = window.visibility === Window.FullScreen ? 0 : 1;
        apply();
    }
    function resume() {
        if (pending)
            apply();
    }
    function apply() {
        if (!ready)
            return;
        if (suspended || !window.visible) {
            pending = true;
            return;
        }
        pending = false;
        let mode = preferences.displayMode;
        const controller = controllerSeen && preferences.controllerFullscreen;
        let full;
        if (modes) {
            const names = ["windowed", "maximized", "fullscreen"];
            const index = (override + 1) * 6 + (controller ? 3 : 0) + Math.max(0, names.indexOf(mode));
            mode = names[modes[index]];
            full = mode === "fullscreen";
        } else {
            full = override >= 0 ? override === 1 : mode === "fullscreen" || controller;
        }
        applying = true;
        if (full && window.visibility !== Window.FullScreen)
            window.showFullScreen();
        else if (!full && mode === "maximized" && window.visibility !== Window.Maximized)
            window.showMaximized();
        else if (!full && mode !== "maximized" && window.visibility !== Window.Windowed)
            window.showNormal();
        applying = false;
    }
    property Connections preferenceEvents: Connections {
        target: policy.preferences
        function onControllerFullscreenChanged() { policy.apply(); }
    }
    property Connections windowEvents: Connections {
        target: policy.window
        function onVisibilityChanged() {
            const current = policy.window.visibility;
            if (policy.ready && !policy.suspended && !policy.applying && policy.previousVisibility === Window.FullScreen && (current === Window.Windowed || current === Window.Maximized))
                policy.override = 0;
            policy.previousVisibility = current;
        }
    }
}
