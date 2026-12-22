// Run this file explicitly from an output directory to refresh the guide.
import QtQuick
import QtTest
import ".." as Gallery

TestCase {
    name: "GalleryPreviews"
    when: windowShown
    Component { id: fixture; Gallery.Main {} }
    function test_capture() {
        failOnWarning(/.*/)
        const app = createTemporaryObject(fixture, this)
        tryVerify(() => app.smokeShelf())
        for (const [name, page, light] of [["night", 0, false], ["print", 0, true],
                                           ["library", 4, false], ["settings", 6, true]]) {
            app.section = page
            app.light = light
            if (name === "settings") {
                const form = findChild(app, "demoSettings")
                form.edit("direction", "Darker")
                form.edit("strength", 9)
            }
            waitForRendering(app.contentItem)
            grabImage(app.contentItem).save(name + ".png")
        }
    }
}
