"""Stage notices from the pinned source trees alongside the application."""
from pathlib import Path
import shutil
import sys

out = Path(sys.argv[1])
out.mkdir(parents=True, exist_ok=True)
for component, source in {
    'Inter': 'ui/windows/assets/Inter-OFL.txt',
    'Material': 'ui/windows/assets/material/LICENSE',
    'SDK-UI': 'sdk/client/qml/LICENSE',
    'qmdnsengine': 'deps/mdns/LICENSE.txt',
    'moonlight-common-c': 'deps/common/LICENSE.txt',
    'enet': 'deps/common/enet/LICENSE',
    'nanors': 'deps/common/nanors/LICENSE',
    'PyroWave': 'deps/qt/pyrowave/pyrowave/LICENSE',
    'Granite': 'deps/qt/pyrowave/pyrowave/Granite/LICENSE',
    'volk': 'deps/qt/pyrowave/pyrowave/Granite/third_party/volk/LICENSE.md',
    'LZ4': 'deps/qt/third-party/lz4/LICENSE',
}.items():
    shutil.copyfile(source, out / f'{component}.txt')
