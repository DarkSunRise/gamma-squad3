"""Do two installations have the same mods? Before a release: the server's Game and one that Squad3.exe has just made.

  python mt/compare.py SERVER\\Game FRIEND\\build\\mt\\Game

Settings, scripts and shaders are compared by content, the big files by name and size.
"""
import hashlib
import os
from pathlib import Path
import sys

OWN = {'axr_options.ltx', 'cache_dbg.ltx', '.ds_store'}  # the game and the system write these
TEXT = {'.ltx', '.xml', '.script', '.lua', '.s', '.h', '.ps', '.vs', '.hs', '.ds', '.cs', '.gs', '.hlsl', '.spawn', '.seq'}


def files(game):
    return {str(path.relative_to(game)).lower(): path for top in ('gamedata', 'db')
            for folder, _, names in os.walk(game/top) for name in names
            if name.lower() not in OWN and (path := Path(folder)/name)}


def differences(first, second):
    one, two = files(first), files(second)
    for name in sorted(one.keys() | two.keys()):
        a, b = one.get(name), two.get(name)
        if not a or not b:
            yield f'only in {first if a else second}: {name}'
        elif a.stat().st_size != b.stat().st_size or (
                a.suffix.lower() in TEXT and not os.path.samefile(a, b) and
                hashlib.sha256(a.read_bytes()).digest() != hashlib.sha256(b.read_bytes()).digest()):
            yield f'differs: {name}'


if __name__ == '__main__':
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    found = list(differences(*map(Path, sys.argv[1:])))
    print('\n'.join(found) or 'The same mods')
    raise SystemExit(bool(found))
