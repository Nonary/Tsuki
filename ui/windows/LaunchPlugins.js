.pragma library
.import "plugins/Multiseat.js" as Multiseat

// Only packaged code constructs actions. Never interpret peer-supplied UI.
function project(snapshot, hostName, demo) {
    if (snapshot && Object.keys(snapshot).length)
        return Multiseat.project(snapshot, hostName, demo);
    return {actions: [], preference: {}, withdrawn: {}, prepare: function() { return {}; }};
}
