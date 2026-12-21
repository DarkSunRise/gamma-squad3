"""Verify the locked source inputs without modifying the developer's Git index."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

tools = Path(__file__).resolve().parent
repo = tools.parent
work = Path(os.environ.get('SQUAD_MT_ROOT', repo))/'build/mt'
engine = Path(os.environ.get('SQUAD_MT_ENGINE', work/'engine'))
pins = json.loads((tools/'lock.json').read_text('utf8'))

def digest(path):
    with path.open('rb') as f:
        return hashlib.file_digest(f, 'sha256').hexdigest()

def check(path, expected):
    if digest(path) != expected:
        raise ValueError(f'Unexpected SHA256 for {path}')

def source():
    check(repo/'versions.json', pins['versions_sha256'])
    check(tools/'steamworks164.patch', pins['patch'])
    with tempfile.TemporaryDirectory(dir=work) as tmp:
        env = dict(os.environ, GIT_INDEX_FILE=str(Path(tmp)/'index'))
        def git(*args):
            subprocess.run(['git', *args], cwd=engine, env=env, check=True)
        git('read-tree', pins['xrRazom'])
        git('apply', '--cached', str(tools/'steamworks164.patch'))
        git('diff', '--exit-code', '--stat', '--ignore-submodules=untracked')
    if pins['xAGNA'] not in (engine/'tools/fetch_mods.ps1').read_text('utf8'):
        raise ValueError('xAGNA source mismatch')

def assets():
    base = engine/'3rd party mods/xAGNA/gamedata'
    files = sorted(p for p in base.rglob('*') if p.is_file())
    listing = ''.join(f'{p.relative_to(base).as_posix()} {digest(p)}\n' for p in files)
    if hashlib.sha256(listing.encode()).hexdigest() != pins['xAGNA_tree']:
        raise ValueError('xAGNA file set differs from pinned revision')

if __name__ == '__main__':
    {'source': source, 'assets': assets}[sys.argv[1]]()
    print('Verified', sys.argv[1])
