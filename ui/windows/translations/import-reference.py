#!/usr/bin/env python3
"""Regenerate the attributed subset of GPL-3.0 Moonlight Qt launcher messages."""
import collections
import json
from pathlib import Path
import re
import subprocess
import sys
import xml.etree.ElementTree as ET

repo = sys.argv[1]
rev = '89a953e2cffc0fb989b2f8439cf202e723743a4a'
root = Path(__file__).resolve().parents[1]
sources = [*root.glob('*.qml'), *(root.parents[1] / 'sdk/client/qml/Streaming/Ui').glob('*.qml')]
strings = {m for p in sources for m in re.findall(r'qsTr\("([^"\\]*)"\)', p.read_text())}
# Only use an alternate source when it is equivalent in this launcher context.
aliases = {
    'Community': 'Join our community on Discord',
    'About Tsuki': 'About Moonlight',
    'Quit Tsuki': 'Quit Moonlight',
    'Quit Tsuki…': 'Quit Moonlight',
    'Mute audio when Tsuki is in the background': 'Mute audio stream when Moonlight is not the active window',
    'Send gamepad input to the host while Tsuki is in the background.':
        "Allows Moonlight to capture gamepad inputs even if it's not the current window in focus",
    'Automatically find PCs on the local network': 'Automatically find PCs on the local network (Recommended)',
}
extra = json.loads((root / 'translations/launcher-new.json').read_text())

def git(*args):
    return subprocess.check_output(['git', '-C', repo, *args])

catalogs = {}
for path in sorted(git('ls-tree', '-r', '--name-only', rev, 'app/languages').decode().splitlines()):
    if not path.endswith('.ts'):
        continue
    lang = Path(path).stem.removeprefix('qml_')
    translations = collections.defaultdict(set)
    for message in ET.fromstring(git('show', rev + ':' + path)).iter('message'):
        t = message.find('translation')
        source = message.findtext('source')
        if t is not None and t.text and not len(t) and not t.get('type'):
            translations[source].add(t.text)
    catalog = {}
    for source in sorted(strings):
        options = translations.get(source) or translations.get(aliases.get(source))
        if options and len(options) == 1:
            text, = options
            # Some translations name the app even when the English label does not.
            text = text.replace('Moonlight', 'Tsuki')
            if sorted(re.findall(r'%\d+', text)) == sorted(re.findall(r'%\d+', source)):
                catalog[source] = text
    catalog.update(extra.get(lang, {}))
    catalogs[lang] = catalog
with (root / 'launcher-languages.json').open('w') as f:
    lines = (f'  {json.dumps(lang)}: {json.dumps(cat, ensure_ascii=False, sort_keys=True)}' for lang, cat in catalogs.items())
    f.write('{\n' + ',\n'.join(lines) + '\n}\n')
