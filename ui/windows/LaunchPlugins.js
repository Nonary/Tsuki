.pragma library
.import "plugins/Multiseat.js" as Multiseat

// Only packaged code constructs actions. Never interpret peer-supplied UI.
function project(snapshot, hostName, demo, context) {
    if (snapshot && Object.keys(snapshot).length)
        return Multiseat.project(snapshot, hostName, demo, context);
    // No provider has supplied an action for the current library.
    return {
        actions: [], preference: {}, withdrawn: {}, suppressAutomatic: context.hosted,
        prepare: function() {
            return context.hosted ? {error: qsTr("No hosted launch action is available. Reopen the library.")} : {};
        }
    };
}
