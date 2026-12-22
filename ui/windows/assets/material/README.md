# Google Material Icons — Filled

This launcher bundles a small subset of [Google Material Icons](https://github.com/google/material-design-icons)
by Google, licensed under the [Apache License, Version 2.0](LICENSE). These are
the **filled** (`materialicons`) 24 px SVG originals, not Material Symbols or
a third-party approximation. Files are renamed only; Qt applies color at render
time. No icon font, theme pack, or network fetch is required at runtime.

## Sources

All SVGs and `LICENSE` come from commit
[`10ecc14790612ca8fd164e3f4ffe9c16fc50d5b7`](https://github.com/google/material-design-icons/tree/10ecc14790612ca8fd164e3f4ffe9c16fc50d5b7).
Upstream path for each: `src/<category>/<name>/materialicons/24px.svg`.

| Category | Names |
| --- | --- |
| action | `check_circle`, `extension`, `info`, `search`, `settings`, `system_update_alt`, `update`, `verified`, `verified_user`, `visibility` |
| alert | `error_outline` |
| av | `speed` |
| content | `add`, `inventory_2` |
| device | `graphic_eq` |
| file | `download` |
| hardware | `keyboard_arrow_down`, `monitor` |
| image | `auto_awesome`, `brightness_3`, `brightness_5`, `tune` |
| navigation | `chevron_right`, `refresh` |
| social | `public`, `sports_esports` |
| toggle | `toggle_off`, `toggle_on` |

To add a glyph, copy its SVG from the same revision/family, update this list,
`MaterialIcons.js` and `ui.qrc`. Repository metadata may select a key in that
registry; it never supplies a path or URL. Unknown keys show `extension`.

## Packaging check

Bundle Qt Quick Controls (Basic style) and the Qt SVG image format plugin
(`imageformats/qsvg.dll` on Windows, `libqsvg.so` on Linux, `libqsvg.dylib` on
macOS) with its QtSvg library or framework. The SVGs themselves are compiled
into the launcher’s Qt resources. `tst_material_icon.qml` tests rendering with
the installed Qt runtime; also check the Plugins view in the deployed app with
network access off and a high-DPI screen.
