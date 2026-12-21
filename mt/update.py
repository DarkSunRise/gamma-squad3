"""Apply a compatible MT release. Never edit shared hard links in place."""
from datetime import datetime
import json
from pathlib import Path
import shutil

from prepare import require, stage, plugin, verify_game
from verify import tools, work, check, digest, repo


def managed():
    info = json.loads((tools/'runtime.json').read_text('utf8'))
    sources = {Path(path): stage/name for path, name in info['managed'].items()}
    for p in (plugin/'gamedata').rglob('*'):
        if p.is_file():
            sources[p.relative_to(plugin)] = p
    # The MCM config is player state after the first launch.
    for patch in json.loads((repo/'versions.json').read_text('utf8'))['overrides']:
        name = patch['target']
        if name.startswith('gamedata/shaders/') or name.endswith('/axr_options.ltx'):
            continue
        overlay = work/'overlay'/name
        check(overlay, patch['after'])
        sources[Path(name)] = overlay
    return sources


def apply(game, sources):
    require(not game.is_symlink() and game.resolve() == game.absolute(), 'Linked game folder')
    changes = {}
    for rel, src in sources.items():
        dest = game/rel
        require(rel.parts[0] in ('bin','gamedata') and '..' not in rel.parts
                and ':' not in str(rel) and dest.resolve() == dest.absolute()
                and dest.resolve().is_relative_to(game.resolve()), f'Unsafe path: {rel}')
        if not dest.is_file() or digest(dest) != digest(src):
            changes[rel] = src
    if not changes:
        verify_game(game)
        print('MT files already up to date.')
        return
    tx = work/'backups'/datetime.now().strftime('%Y%m%d-%H%M%S-%f')
    print(f'Updating {len(changes)} files. Backup: {tx}')
    for rel, src in changes.items():
        candidate = tx/'new'/rel
        candidate.parent.mkdir(exist_ok=True, parents=True)
        shutil.copyfile(src, candidate)
        check(candidate, digest(src))
        dest = game/rel
        if dest.exists():
            backup = tx/'old'/rel
            backup.parent.mkdir(exist_ok=True, parents=True)
            shutil.copyfile(dest, backup)
            check(backup, digest(dest))
    done = []
    try:
        for rel in changes:
            dest = game/rel
            dest.parent.mkdir(parents=True, exist_ok=True)
            (tx/'new'/rel).replace(dest)
            done.append(rel)
        verify_game(game)
    except BaseException:
        for rel in reversed(done):
            backup = tx/'old'/rel
            if backup.exists():
                backup.replace(game/rel)
            else:
                (game/rel).replace(tx/'new'/rel)
        raise


if __name__ == '__main__':
    apply(work/'Game', managed())
