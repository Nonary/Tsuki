.pragma library

var coverRatio = 0.72

// Native ToolTips accept rich text. Host and app names are plain text.
function plainTooltip(value) {
    return "<span>" + value.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") + "</span>"
}
var typeSizes = { display: 40, title: 28, heading: 22, body: 20, secondary: 18, caption: 16 }

function useDesktopSettings(system, navigation) {
    return !system.isGamescopeSession && system.hasDesktopEnvironment &&
            (navigation.connectedGamepads === 0 ||
             (navigation.inputMethod !== "controller" && navigation.inputMethod !== "touch"))
}

function scale(width, height) { return Math.max(0.75, Math.min(3, Math.min(width / 1280, height / 720))) }
function windowScale(window) {
    if (!window) return 1
    var size = scale(window.width, window.height)
    return window.compactDesktop ? Math.max(0.75, Math.min(1, size * 0.65)) : size
}
function px(value, window) { return Math.round(value * windowScale(window)) }
function typePx(value, window) { return Math.round(value * (Math.max(window && window.compactDesktop ? 0.8 : 0.875, windowScale(window)))) }
function typeSize(role, window) { return typePx(typeSizes[role] || 20, window) }
function gutter(window) { return Math.round(Math.min(px(72, window), window ? window.width * 0.045 : 54)) }
function placeholder(source) { return !source || source.toString().indexOf("no_app_image.png") >= 0 }
