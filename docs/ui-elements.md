# Moonlight UI elements

A [launcher plugin](core-plugins.md#launcher-and-pacing-contracts) can import **Moonlight.Ui 1.0** from the Qt host. It gets 43 reusable elements, a per-scene `Theme` and a `Decoration` loader for custom artwork. The scene owns its layout, navigation and actions. Each element owns its interaction and exposes the same properties and signals across styles.

## Try the gallery

From the repository root with the Qt 6 development tools installed, run

```sh
"$(qmake6 -query QT_INSTALL_BINS)/qml" -I "$PWD/sdk/client/qml" examples/providers/gallery/Main.qml
```

Change **Frame rate** and **Bitrate**, then switch between **Night** and **Print**. Under **Plugin settings**, try **Darker** and an adjustment of **9**. Watch the overrides change, then select **Defaults**. The preview keeps edits in memory, uses fictional hosts and simulated telemetry, and needs no backend or paired PC.


Use Tab and Shift+Tab to move focus. Use arrows to change values, Enter to activate and Escape to cancel. On narrow windows the section picker replaces the sidebar. When the gallery runs as a packaged launcher, the host also supplies controller events. The shoulders change sections.

## Choose an element

The [module directory](https://github.com/Nonary/Streaming-SDK/blob/main/client/qml/Moonlight/Ui/qmldir) lists the exported types. Import with a qualifier to keep native Qt types available alongside them. Each row links to a working example.

| Area | Elements | When to use them |
| --- | --- | --- |
| [Structure](../examples/providers/gallery/Sample.qml) | `Panel`, `Divider`, `Label`, `SectionHeader` | Group controls, separate sections, and render titles, values and plain text. Supply a layout as a panel's `contentItem`. |
| [Actions](../examples/providers/gallery/ControlsPage.qml) | `Button`, `CheckBox`, `Switch`, `RadioButton` | Trigger an action, mark independent choices, change an on/off value or choose one sibling. Buttons also support `primary`, `textOnly`, `selected` and Qt's `checkable`. |
| [Selection](../examples/providers/gallery/FieldsPage.qml) | `Choice`, `Segments`, `ComboBox`, `Swatches` | Cycle a list with a D-pad, expose a few options side by side, browse a longer list in a popup or choose a color. |
| [Numeric input](../examples/providers/gallery/TelemetryPage.qml) | `Slider`, `RangeSlider`, `Stepper` | Adjust one value, set two ordered limits, or make exact changes by a fixed increment. Read `moved`, `first.moved` / `second.moved` or `valueModified` for user edits. |
| [Text input](../examples/providers/gallery/FieldsPage.qml) | `TextField`, `TextArea`, `SearchField` | Enter a single value, write multiline plain text or filter a collection. Set `invalid` for an error outline and provide a reason in the surrounding copy. |
| [Navigation](../examples/providers/gallery/NavigationPage.qml) | `NavItem`, `Breadcrumbs`, `Pager`, `Disclosure` | Switch sections, jump to an ancestor, page a list or expand inline options. Indices start at zero. |
| [Input hints](../examples/providers/gallery/NavigationPage.qml) | `KeyGlyph`, `KeyHint`, `ToolTip` | Draw a key or controller face, pair it with an action, or show a plain-text explanation. Resolve the physical button mapping in the scene. |
| [Status](../examples/providers/gallery/FeedbackPage.qml) | `Badge`, `Notice`, `Toast`, `EmptyState` | Show short status, a persistent issue with a recovery action, a transient message, or a next step when a list is empty. |
| [Operations](../examples/providers/gallery/FeedbackPage.qml) | `ProgressBar`, `BusyIndicator`, `ConfirmDialog` | Show measured or indeterminate progress, signal activity, or ask for confirmation with Cancel focused first. |
| [Streaming](../examples/providers/gallery/LibraryPage.qml) | `HostTile`, `GameTile`, `StreamProfile` | Present host state, cover art with a title fallback, or a wrapping group of resolution, FPS, codec, HDR and bitrate values. Provide an already resolved local cover URL. |
| [Diagnostics](../examples/providers/gallery/TelemetryPage.qml) | `Metric`, `Sparkline`, `LevelMeter`, `Breakdown`, `KeyValue` | Show a value and unit, recent samples, a level from 0 to 1, labeled contributions to a total or a property pair. Assign a fresh array for a new trace. Missing samples break the line. |
| [Plugins](../examples/providers/gallery/SettingsPage.qml) | `SettingRow`, `PluginRow`, `SettingsForm` | Pair an editor with responsive copy, present a provider and an action, or edit a portable settings page with its own draft. |

## Give a scene its own style

A complete minimal QML preview can bind several controls to one theme. Save this as a QML file and run the same `qml -I` command with that file. A packaged launcher also needs the host entry points shown in [Main.qml](../examples/providers/gallery/Main.qml).

```qml
import QtQuick
import QtQuick.Layouts
import Moonlight.Ui 1.0 as Ui

Window {
    width: 420
    height: 220
    visible: true
    color: style.canvas

    Ui.Theme {
        id: style
        accent: "#ffcb80"
        accentText: "#301700"
        radius: 4
        thumbSize: 24
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 24
        Ui.KeyValue {
            theme: style
            Layout.fillWidth: true
            label: "Volume"
            value: Math.round(level.value) + "%"
        }
        Ui.Slider {
            id: level
            theme: style
            Layout.fillWidth: true
            Accessible.name: "Volume"
            from: 0
            to: 100
            value: 65
            stepSize: 1
        }
        Ui.Button {
            theme: style
            text: "Reset"
            onClicked: level.value = 65
        }
    }
}
```

Pass a different `theme` to any subtree's controls to preview two styles at once. For a live switch, bind them to a property like the gallery's `app.skin`. Changing that reference replaces the decorations while preserving the controls, keyboard focus, and draft values.

- [Theme.qml](https://github.com/Nonary/Streaming-SDK/blob/main/client/qml/Moonlight/Ui/Theme.qml) defines colors, type sizes, spacing, corner radius, target height, thumb size, window scaling and reduced motion. Use `accent` with `accentText`. The named tones are `accent`, `muted`, `success`, `warning` and `error`.
- For custom visuals across a scene, supply any of `buttonBackground`, `keyBackground`, `fieldBackground`, `panelBackground`, `sliderTrack` and `sliderThumb`. Each takes a QML `Component`. The fallback handles any omitted slot. The thumb is shared by both slider types. The track slot is for single-value sliders.
- The loaded item's parent is a `Ui.Decoration`. Its `control` is the live item. Bind to its properties, keep decorations free of input handlers, and preserve disabled and focus cues. [PrintTheme.qml](../examples/providers/gallery/PrintTheme.qml) draws its own buttons and thumbs. [TsukiTheme.qml](../ui/windows/TsukiTheme.qml) defines the minimal launcher palette and focus cues.
- For an individual control, Qt's own `background`, `contentItem`, `indicator` or `handle` remain available where supported. [ConsoleButton.qml](../ui/windows/ConsoleButton.qml) keeps Tsuki's play and material icons this way.
- For controls with an ordinary writable QML `currentIndex`, use an explicit `Binding { target: picker; property: "currentIndex"; value: modelIndex }` and update the owner from `onActivated` if the model must stay authoritative. [SettingsForm.qml](https://github.com/Nonary/Streaming-SDK/blob/main/client/qml/Moonlight/Ui/SettingsForm.qml) demonstrates this for reset and reload.

## Remember a launcher theme

Add an optional `theme` field of kind `choice` to the `settings` array in your [launcher binding](../examples/providers/gallery/launcher-ui.json). Its strings are the stored values, so keep them stable between releases. The plugin supplies the artwork and maps each choice to a style. The host never interprets a theme name as a resource path.

```json
{"key":"theme","kind":"choice","label":"Theme","choices":["Night","Print"],"default":"Night"}
```

In a launcher with root ID `app`, import `Moonlight.Ui 1.0 as Ui` and connect the preference to the active UI plugin.

```qml
Ui.ThemePreference {
    id: appearance
    manager: backend.plugins
    providerId: app.launcherPreferences.uiProviderId
    Component.onCompleted: load()
    onFailed: message => notification.show(message)
}
readonly property Ui.Theme skin: appearance.current === "Print" ? printTheme : night
```

Bind a picker to `appearance.choices` when `appearance.available` is true. Call `appearance.select(name)` on user activation. The helper preserves the other settings on that page, saves against its revision and follows confirmed changes from the host editor. Choosing the default clears the theme override. Use a fallback style while loading or when the backend has no theme field.

The [gallery](../examples/providers/gallery/Main.qml) saves Night or Print when packaged. Its standalone preview keeps the choice in memory. Tsuki uses a fixed palette. The [live test](../scripts/test-plugin-library.sh) checks that the gallery retains its preference across restarts.

## Render real plugin settings

Only a trusted, package-selected [launcher provider](core-plugins.md) supplies QML. A native or managed plugin declares [portable settings](plugin-protocol.md#portable-plugin-settings). The launcher chooses their appearance. The gallery's extra elements are available to scene authors. The wire format continues to support `boolean`, `choice` and `integer` fields. Repository metadata cannot select executable delegates, images or styles.

1. Call `backend.plugins.run("state", [])` when idle. After a successful reply, choose a page by ID from `backend.plugins.settingsPages`. Pass it to `form.load(page)` on a `Ui.SettingsForm`. Only load a new snapshot when starting or deliberately reloading an edit.
2. The form exposes `firstControl`, `controls()`, `dirty`, `canSave`, `defaults()` and `overrides()`. Use `onNavigate` and `onAccepted` to connect your focus order. A reset changes the draft. Saving the reset removes explicit pins. Untouched pins survive other edits.
3. On explicit save, send `backend.plugins.run("save-settings", [page.id, page.revision, JSON.stringify(form.overrides())])`. Disable competing writes while busy. On success, load the returned page. On a stale revision, let the user review a fresh read. The backend owns validation and persistence.
4. A scene can delegate the entire edit to `backend.plugins.showSettings(page.id)`. The host's recovery window also works without a launcher scene. See the [real companion test](../scripts/test-launcher-provider.sh).

## Package and test

The Qt executable embeds [elements.qrc](https://github.com/Nonary/Streaming-SDK/blob/main/client/qml/elements.qrc) under the Qt resource import path. The stock scene, recovery editor and source tests import the same Moonlight.Ui module. A provider's [scene.qrc](../examples/providers/gallery/scene.qrc) contains its entry point, styles and assets. Rebuild the host and scene together when adopting this module. An older executable may lack the import.

From the repository root, run the following checks with Qt 6. The last command expects a built launcher and backend and stages a disposable copy.

```sh
export QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software QT_QUICK_CONTROLS_STYLE=Basic
qtbin=$(qmake6 -query QT_INSTALL_BINS)
"$qtbin/qmltestrunner" -import sdk/client/qml -input ui/windows/tests/tst_ui_elements.qml
"$qtbin/qmltestrunner" -import "$PWD/sdk/client/qml" -input examples/providers/gallery/tests
"$qtbin/qmllint" -I sdk/client/qml sdk/client/qml/Moonlight/Ui/*.qml examples/providers/gallery/*.qml
bash scripts/test-launcher-provider.sh /path/to/built/Moonlight7 target/debug/moonlight-7
```

To refresh the four pictures above, use the same environment and run

```sh
root=$PWD
mkdir -p docs/ui-captures/elements
(cd docs/ui-captures/elements && QT_SCALE_FACTOR=1 QT_FONT_DPI=96 \
  "$qtbin/qmltestrunner" -import "$root/sdk/client/qml" -input "$root/examples/providers/gallery/tests/Capture.qml")
```

## Candidates for a later pass

These are design options outside the current exports. I would prioritize the first two groups because several Tsuki pages already solve versions of those problems.

| Area | Possible additions |
| --- | --- |
| Library browsing | Virtualized poster shelf, searchable grid, game details drawer, recent-title carousel, multi-select filter chips, sort menu |
| Controller input | Remappable chord recorder, controller family picker, stick dead-zone editor, trigger meter, button diagram, controller keyboard |
| Connection flow | Host address editor, pairing progress steps, cancelable connection overlay, reconnect countdown, host identity review |
| Streaming preferences | Resolution pair editor, frame rate presets, bitrate recommendation marker, HDR capability row, codec compatibility matrix, device selector |
| Diagnostics | Frame time histogram, percentile table, packet loss timeline, jitter graph, threshold marker, export queue |
| Plugin management | Dependency tree, permissions summary, version picker, changelog viewer, settings diff, per-field reset and conflict review |
