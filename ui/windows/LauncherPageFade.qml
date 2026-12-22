import QtQuick

NumberAnimation {
    property bool reducedMotion: false
    property bool ready: false
    property Item activePage
    property Item fadingPage
    property: "opacity"
    target: fadingPage
    from: 0
    to: 1
    duration: 130
    function finishFade() {
        stop();
        if (fadingPage)
            fadingPage.opacity = 1;
        fadingPage = null;
    }
    onActivePageChanged: {
        finishFade();
        if (ready && activePage && !reducedMotion) {
            fadingPage = activePage;
            start();
        }
    }
    onReducedMotionChanged: if (reducedMotion) finishFade()
}
