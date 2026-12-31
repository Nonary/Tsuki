.pragma library

function isolatedAction(options) {
    return Object.assign({
        id: "gameIsolated", choice: "isolated", icon: "play",
        label: qsTr("Launch in isolated session")
    }, options);
}

// The console already contains the service launcher. Only the managed
// desktop uses the same host grant and reports the game's own activity.
function project(seats, hostName, demoSelected, context) {
    const managedOnly = context.hosted;
    const canIsolate = !demoSelected && !!hostName &&
        (seats.state === "local" || (!managedOnly && seats.state === "ready"));
    const canConsole = !managedOnly && (canIsolate || (!!hostName &&
        ["console-only", "conflict", "unpaired", "offline", "incompatible"].includes(seats.state)));
    function describe() {
        if (managedOnly)
            return canIsolate ? "" : qsTr("Enable Multiseat in Plugins and a managed isolated desktop on this host, then reopen the library.");
        switch (seats.state) {
        case "console-only": return qsTr("Only the Windows console is available. Isolation requires a separate Windows session with its own display.");
        case "disabled": return qsTr("%1 supports Multiseat. Enable the included plugin to choose a desktop.").arg(hostName);
        case "unavailable": return qsTr("Multiseat is unavailable. Check the included plugin and its settings.");
        case "unsupported": return qsTr("This PC requires a different version of Multiseat.");
        case "offline": return qsTr("Can’t verify the isolated desktop on port %1. Check that it’s running and paired, then reopen the library.").arg(seats.port);
        case "incompatible": return qsTr("Port %1 does not offer a compatible isolated desktop. Check Multiseat settings.").arg(seats.port);
        case "unpaired": return qsTr("Pair the isolated desktop on this PC at port %1, then reopen this library.").arg(seats.port);
        case "conflict": return qsTr("Choose a different isolated desktop port in Multiseat settings.");
        case "isolated": return qsTr("This library belongs to the isolated desktop.");
        default: return seats.always && !canIsolate ? qsTr("Isolated sessions are unavailable. Check Multiseat or turn off the default in Host settings.") : "";
        }
    }
    const message = describe();
    const preference = managedOnly ? {} : {
        id: "alwaysIsolated", visible: canIsolate || !!seats.always, checked: seats.always === true,
        label: qsTr("Always launch in an isolated session"),
        description: qsTr("For %1 only. Choose Console session in a game’s options to override this once. Multiseat sends input and audio to the focused window.").arg(hostName)
    };
    const isolatedRow = isolatedAction(managedOnly ?
        {available: canIsolate, primary: true, resume: qsTr("Resume isolated session")} :
        {available: canIsolate});
    const actions = managedOnly ? (canIsolate ? [isolatedRow] : []) : [
        {id: "configureMultiseat", settings: "core.multiseat", icon: "tune", label: qsTr("Multiseat settings"),
         available: ["disabled", "unavailable", "unpaired", "conflict", "offline", "incompatible"].includes(seats.state)},
        isolatedRow,
        {id: "gameConsole", choice: "console", icon: "play", available: canConsole, label: qsTr("Launch in console session"), resume: qsTr("Resume console session")}
    ];
    if (canIsolate && seats.state === "local" && seats.isolatedGame && seats.generation) {
        actions.push({
            id: "gameQuitIsolatedButton", icon: "error_outline", available: true,
            appId: seats.isolatedGame, label: qsTr("Quit isolated game…"),
            cancel: {
                provider: "core.multiseat", generation: seats.generation,
                title: qsTr("Quit isolated game?"), confirm: qsTr("Quit isolated game"),
                message: qsTr("Close %1 in this device’s isolated session? Unsaved progress may be lost. The console stays open.")
            }
        });
    }
    return {
        actions, preference, message,
        primary: preference.checked ? qsTr("Play isolated") : "",
        play: preference.checked ? qsTr("Play · Isolated session") : "",
        quit: canConsole ? qsTr("Quit console game…") : "",
        suppressAutomatic: managedOnly || !!seats.viewingElsewhere,
        withdrawn: managedOnly ? {} : {always: seats.always},
        prepare: function(choice) {
            const isolated = choice === "isolated" || (!choice && (managedOnly || preference.checked));
            if ((managedOnly && !isolated) || (isolated && !canIsolate) || (choice === "console" && !canConsole))
                return {error: message || qsTr("This session is unavailable. Reopen the library.")};
            if (isolated) return {replace: seats.state === "local" ? "--seat=isolated" : "--seat=isolated:" + seats.port,
                                  stage: managedOnly ? qsTr("Opening the isolated desktop…") : qsTr("Checking the isolated desktop on %1…").arg(hostName)};
            // An exclusive console reservation cannot join an existing stream.
            // Leave ordinary Play and Resume on the standard protocol path.
            if (choice === "console") return {append: "--seat=console", stage: qsTr("Checking the console session on %1…").arg(hostName)};
            return {};
        }
    };
}
