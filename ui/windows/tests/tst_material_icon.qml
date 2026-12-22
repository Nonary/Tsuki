import QtQuick
import QtQuick.Layouts
import QtTest
import ".."
import "../assets/material/MaterialIcons.js" as MaterialIcons

TestCase {
    name: "MaterialIcon"
    when: windowShown
    visible: true
    // Leave room for QtTest versions that crop in logical coordinates.
    width: glyph.size * Math.ceil(Screen.devicePixelRatio)
    height: width

    MouseArea {
        id: row
        anchors.fill: parent
        palette.text: "#247ca4"
        property int clicks: 0
        onClicked: ++clicks
        MaterialIcon { id: glyph; size: 48 }
    }

    function test_names_data() {
        return MaterialIcons.names.map(name => ({tag: name, key: name}));
    }
    function test_names(data) {
        glyph.name = data.key;
        compare(glyph.resolvedName, data.key);
        compare(glyph.source, Qt.resolvedUrl("../assets/material/" + data.key + ".svg"));
        compare(glyph.width, glyph.size);
        compare(glyph.height, glyph.size);
        verifyTinted();
    }
    // Check actual pixels, not just that the URL looks right. This also catches
    // missing QtSvg deployment and control styles losing the inherited tint.
    function verifyTinted() {
        verify(waitForRendering(glyph));
        const image = grabImage(row);
        for (let y = 0; y < image.height; ++y) {
            for (let x = 0; x < image.width; ++x) {
                if (Qt.colorEqual(image.pixel(x, y), row.palette.text)) return;
            }
        }
        fail(glyph.name + " did not render with the inherited palette");
    }
    function test_untrusted_names() {
        const defaultSource = Qt.resolvedUrl("../assets/material/extension.svg");
        for (const key of ["", "unsupported", "../outside", "qrc:/Main.qml", "https://example.invalid/icon.svg",
                           "/absolute", "data:image/svg+xml,hi", "__proto__", "constructor", "toString"]) {
            glyph.name = key;
            compare(glyph.resolvedName, "extension");
            compare(glyph.source, defaultSource);
        }
    }
    Component {
        id: layoutFixture
        RowLayout {
            property alias glyph: flexGlyph
            width: 36; height: 24
            MaterialIcon {
                id: flexGlyph
                Layout.fillWidth: true
                Layout.fillHeight: true
            }
        }
    }
    function test_resizing_layout_does_not_loop() {
        failOnWarning(/Binding loop/);
        const layout = createTemporaryObject(layoutFixture, row);
        verify(layout !== null);
        tryCompare(layout.glyph, "width", 36);
        layout.width = 18;
        tryCompare(layout.glyph, "width", 18);
        layout.height = 42;
        tryCompare(layout.glyph, "height", 42);
        // Layout controls the bounds without changing the requested size.
        compare(layout.glyph.implicitWidth, 24);
        compare(layout.glyph.implicitHeight, 24);
    }
    function test_tint_and_hit_target() {
        glyph.name = "add";
        row.palette.text = "#ca9047";
        compare(glyph.color, row.palette.text);
        verifyTinted();
        mouseClick(glyph);
        compare(row.clicks, 1);
        verify(!glyph.activeFocus);
    }
}
