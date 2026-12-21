"""Prepare five disposable copies for group.ps1, without modifying Game or Peer."""
import argparse
from pathlib import Path
import re
import shutil
import tempfile

import prepare
from verify import tools, work


def create(root, index):
    dest = root/f'Group{index}'
    if dest.exists():
        raise FileExistsError(f'Use a fresh build directory. Already present: {dest}')
    base = root/'Game'
    with tempfile.TemporaryDirectory(dir=root, prefix='GroupSetup-') as name:
        game = Path(name)/dest.name
        game.mkdir()
        seen = set()
        for sub in ('gamedata', 'db', 'appdata'):
            prepare.copy_tree(base, sub, game, seen, True)
        # Game may already have QA enabled. Use the baseline MCM, never live state.
        shutil.copyfile(root/'overlay/gamedata/configs/axr_options.ltx',
                        game/'gamedata/configs/axr_options.ltx')
        for f in ('fsgame.ltx','default-44100.mhr','default-48000.mhr'):
            shutil.copyfile(base/f,game/f)
        for src in (base/'bin').rglob('*'):
            if src.is_file() and (src.suffix.lower()=='.dll' or src.name=='alsoft.ini' or 'licenses' in src.parts):
                dst = game/src.relative_to(base)
                dst.parent.mkdir(exist_ok=True,parents=True)
                shutil.copyfile(src,dst)
        shutil.copytree(prepare.stage/'Anomaly/bin',game/'bin',dirs_exist_ok=True)
        (game/'appdata').mkdir(exist_ok=True)
        shutil.copyfile(base/'appdata/user.ltx',game/'appdata/user.ltx')
        (game/'logs').mkdir()
        prepare.work=game  # qa() stores the MCM backup here
        prepare.qa(game,False)
        profile = 'peer' if index else 'host'
        cfg = game/f'qa-{profile}/qa.ltx'
        settings = dict(xrr_player_name=f'SquadQA{index}',xrr_host_lan_port=28747,
                        xrr_max_players=4,texture_lod=3,r__detail_radius=50,
                        snd_cache_size=64,r__no_ram_textures='on')
        data = cfg.read_bytes()
        for key,value in settings.items():
            data=re.sub(rb'(?m)^'+key.encode()+rb' [^\r\n]*\r?\n?',b'',data)
            data+=f'{key} {value}\r\n'.encode()
        cfg.write_bytes(data)
        prepare.verify_game(game)
        if any(game.rglob('xrrazom_lan_id.bin')):
            raise RuntimeError('LAN identity must be created by each process on first launch')
        game.rename(dest)
    print('Ready',dest,flush=True)


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--root',type=Path,default=work)
    root=parser.parse_args().root.resolve(strict=True)
    if ' ' in str(root) or ' ' in str(tools):
        raise ValueError('Use paths without spaces')
    prepare.engine=root/'engine'
    prepare.stage=prepare.engine/'_build/_stage'
    prepare.verify_game(root/'Game')
    if shutil.disk_usage(root).free<12*1024**3:
        raise RuntimeError('Need free space for five private settings, bins and caches')
    for i in range(5):
        create(root,i)
