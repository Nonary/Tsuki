.pragma library

// Labels, session policy and CLI arguments come from this linked provider.
function project(seats, hostName, demoSelected) {
    const canIsolate = !demoSelected && !!hostName && (seats.state === "ready" || seats.state === "local");
    const canConsole = canIsolate || (!!hostName && ["console-only", "conflict", "unpaired", "offline", "incompatible"].includes(seats.state));
    function describe() {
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
    const preference = {
        id: "alwaysIsolated", visible: canIsolate || !!seats.always, checked: seats.always === true,
        label: qsTr("Always launch in an isolated session"),
        description: qsTr("For %1 only. Choose Console session in a game’s options to override this once. Multiseat sends input and audio to the focused window.").arg(hostName)
    };
    const actions = [
        {id: "configureMultiseat", settings: "core.multiseat", icon: "tune", label: qsTr("Multiseat settings"),
         available: ["disabled", "unavailable", "unpaired", "conflict", "offline", "incompatible"].includes(seats.state)},
        {id: "gameIsolated", choice: "isolated", icon: "play", available: canIsolate, label: qsTr("Launch in isolated session")},
        {id: "gameConsole", choice: "console", icon: "play", available: canConsole, label: qsTr("Launch in console session"), resume: qsTr("Resume console session")}
    ];
    return {
        actions, preference, message,
        primary: seats.always ? qsTr("Play isolated") : "",
        play: seats.always ? qsTr("Play · Isolated session") : "",
        quit: canConsole ? qsTr("Quit console game…") : "",
        suppressAutomatic: !!seats.viewingElsewhere,
        withdrawn: {always: seats.always},
        prepare: function(choice) {
            const isolated = choice === "isolated" || (!choice && seats.always === true);
            if ((isolated && !canIsolate) || (choice === "console" && !canConsole))
                return {error: message || qsTr("This session is unavailable. Reopen the library.")};
            if (isolated) return {replace: seats.state === "local" ? "--seat=isolated" : "--seat=isolated:" + seats.port,
                                  stage: qsTr("Checking the isolated desktop on %1…").arg(hostName)};
            if (canConsole) return {append: "--seat=console", stage: qsTr("Checking the console session on %1…").arg(hostName)};
            return {};
        }
    };
}
