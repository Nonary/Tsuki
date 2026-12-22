# Launcher translations

`../launcher-languages.json` includes a subset of translations by the Moonlight
Qt contributors, from `app/languages/qml_*.ts` at [Nonary/moonlight-qt revision
89a953e2](https://github.com/Nonary/moonlight-qt/tree/89a953e2cffc0fb989b2f8439cf202e723743a4a/app/languages),
under the GNU GPL v3 (see `../LICENSE`). The import keeps compatible launcher
messages and adds the entries in `launcher-new.json`. Regenerate from the
client root with:

```sh
python3 ui/windows/translations/import-reference.py ../moonlight-qt
```

The launcher embeds the result; it does not read the sibling tree at build or
runtime. Translation coverage varies. Strings not in the selected catalog use
English. `Automatic` follows the system's UI language order; the saved choice
is a language ID, not a translated name.
