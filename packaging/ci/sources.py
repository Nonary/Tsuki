"""Fetch just the pinned native inputs that aren't in the Tsuki and SDK checkouts."""
from pathlib import Path
import re
import subprocess


def git(*args):
    subprocess.run(['git', *args], check=True)


def checkout(path, repo, commit, *paths):
    git('init', '--quiet', path)
    git('-C', path, 'remote', 'add', 'origin', f'https://github.com/{repo}.git')
    if paths:
        git('-C', path, 'sparse-checkout', 'set', *paths)
    git('-C', path, 'fetch', '--no-tags', '--depth=1', 'origin', commit)
    git('-C', path, 'checkout', '--detach', commit)


# build.rs exports the three Git objects at build time. Keep the gitlinks intact.
common = re.search(r'const COMMON: &str = "([0-9a-f]{40})";', Path('client/build.rs').read_text())
checkout('deps/common', 'Nonary/moonlight-common-c', common[1])
git('-C', 'deps/common', 'submodule', 'update', '--init', '--depth=1', 'enet', 'nanors')
checkout('deps/mdns', 'cgutman/qmdnsengine', '920c097ffa742e2968290f15d4dde6693aec02e5')
checkout('deps/qt', 'Nonary/moonlight-qt', 'd3c96b9fc50d01211b4c29d9068d2698d1799029',
         'pyrowave', 'third-party/lz4', 'app/streaming/video/pyrowave')
