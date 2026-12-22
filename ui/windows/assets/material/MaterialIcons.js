.pragma library

// The only names that can reach the local resource resolver. This is a value
// lookup (not a JS object-property lookup): even "constructor" falls back.
var names = Object.freeze([
    "add", "auto_awesome", "brightness_3", "brightness_5", "check_circle",
    "chevron_right", "download", "error_outline", "extension", "graphic_eq",
    "info", "inventory_2", "keyboard_arrow_down", "monitor", "public", "refresh",
    "search", "settings", "speed", "sports_esports", "system_update_alt",
    "toggle_off", "toggle_on", "tune", "update", "verified", "verified_user", "visibility"
]);

function resolve(name) {
    return names.indexOf(name) >= 0 ? name : "extension";
}
