import QtQuick

QtObject {
    id: policy
    required property Window window
    required property var preferences
    property var modes: null
    // In a scene worker, only the host has a real display. Keep the render
    // window resizable and reflect the host's acknowledged mode instead.
    property string hostMode: ""
    readonly property bool fullscreen: hostMode ? hostMode === "fullscreen" : window.visibility === Window.FullScreen
    signal modeRequested(string mode)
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
            // The isolated host already has the provider's first-attach choice.
            if (!hostMode) apply();
        }
    }
    function choose(mode) {
        override = mode === "fullscreen" ? 1 : 0;
        preferences.displayMode = mode;
        apply();
    }
    function toggle() {
        override = fullscreen ? 0 : 1;
        apply();
    }
    function resume() {
        if (pending)
            apply();
    }
    function resolvedMode(connected) {
        const mode = preferences.displayMode;
        const controller = connected && preferences.controllerFullscreen;
        if (modes) {
            const names = ["windowed", "maximized", "fullscreen"];
            const index = (override + 1) * 6 + (controller ? 3 : 0) + Math.max(0, names.indexOf(mode));
            return names[modes[index]];
        }
        const full = override >= 0 ? override === 1 : mode === "fullscreen" || controller;
        return full ? "fullscreen" : mode === "maximized" ? "maximized" : "windowed";
    }
    function apply() {
        if (!ready)
            return;
        if (suspended || !window.visible) {
            pending = true;
            return;
        }
        pending = false;
        const mode = resolvedMode(controllerSeen);
        if (hostMode) {
            modeRequested(mode);
            return;
        }
        const full = mode === "fullscreen";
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
            if (!policy.hostMode && policy.ready && !policy.suspended && !policy.applying && policy.previousVisibility === Window.FullScreen && (current === Window.Windowed || current === Window.Maximized))
                policy.override = 0;
            policy.previousVisibility = current;
        }
    }
}
