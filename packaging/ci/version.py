"""Set one release version in the disposable checkout before any compilation."""
import json
from pathlib import Path
import re
import sys


def version(requested, current):
    value = requested.removeprefix('v') if requested else current
    if not re.fullmatch(r'(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,4})', value):
        raise ValueError('Expected a release version like v1.2.3')
    if any(int(n) > limit for n, limit in zip(value.split('.'), (255, 255, 65535))):
        raise ValueError('Version exceeds MSI upgrade limits')
    return value


def stamp(requested):
    manifest = Path('client/Cargo.toml')
    lock = Path('Cargo.lock')
    setup = Path('packaging/windows/setup/Product.json')
    product = json.loads(setup.read_text())
    old = product['Version']
    value = version(requested, old)
    marker = f'name = "moonlight-7"\nversion = "{old}"'
    if product['PackageVersion'] != old or any(f.read_text().count(marker) != 1 for f in (manifest, lock)):
        raise ValueError('Cargo.toml, Cargo.lock and Product.json must agree before stamping')
    if value != old:
        for f in (manifest, lock):
            f.write_text(f.read_text().replace(marker, f'name = "moonlight-7"\nversion = "{value}"'))
        product['Version'] = product['PackageVersion'] = value
        setup.write_text(json.dumps(product, indent=4) + '\n')
    return value


if __name__ == '__main__':
    print(stamp(sys.argv[1]))
