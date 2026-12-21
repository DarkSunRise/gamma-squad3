"""Assemble the locked MO2 file order in a separate game and generate isolated test profiles."""
import argparse
import os
from pathlib import Path
import re
import secrets
import shutil
import subprocess
import tempfile

from verify import tools, repo, pins, work, engine, digest, check

stage = engine/'_build/_stage'
plugin = tools/'coop'
assets = {'.dds','.ogf','.omf','.ogg','.wav','.thm','.geom','.geomx','.cform','.avi','.ogm'}
exclude = {'.mohidden','.log','.pdb','.mdmp','.dmp','.zip','.rar','.7z','.exe','.py','.ps1','.bat','.cmd','.lnk','.url','.tmp','.bak'}

def require(ok, message):
    if not ok:
        raise ValueError(message)

def copy_tree(parent, sub, target, seen, link_assets):
    for folder, dirs, names in os.walk(parent/sub):
        dirs[:] = [n for n in dirs if not n.lower().endswith('.mohidden') and n not in ('.git','__pycache__')]
        rel = Path(folder).relative_to(parent)
        for name in names:
            key = rel/name
            if key in seen or key.suffix.lower() in exclude:
                continue
            if sub=='appdata' and not name.lower().startswith(('grading_', 'atmos_')):
                continue
            if name in ('modxml_xrr_test.script','xrrazom_lan_id.bin'):
                continue
            src, dst = parent/key, target/key
            dst.parent.mkdir(exist_ok=True,parents=True)
            if link_assets and (key.parts[0]=='db' or key.suffix.lower() in assets):
                os.link(src,dst)
            else:
                shutil.copyfile(src,dst)
            seen.add(key)

def build(gamma, peer, link_assets):
    target = work/('Peer' if peer else 'Game')
    require(not target.exists(), f'{target} already exists')
    base = work/'Game' if peer else gamma/'Anomaly'
    require((base/'db/files.db0').is_file(), 'Missing Anomaly data')
    if link_assets:
        require(target.drive.lower()==base.drive.lower(), 'Use --copy for a different volume')
    seen = set()
    with tempfile.TemporaryDirectory(dir=work) as temp:
        tmp = Path(temp)
        out = tmp/'install'
        out.mkdir()
        if peer:
            layers = [base]
        else:
            enabled = [s[1:] for s in (repo/'profile/modlist.txt').read_text('utf-8-sig').splitlines() if s.startswith('+')]
            require(enabled[:2]==['Squad3 Casual Coop','xrRazom 1.5 local'], 'Review the MO2 order')
            mods = [gamma/'MO2/mods'/name for name in enabled[2:]]
            for m in mods:
                require(m.is_dir(), f'Missing mod {m.name}')
            # Use the exact option supplied with the hotfix. PR 166 predates it.
            archives = []
            for name, sha in pins['archives'].items():
                archive = next((p/name for p in (gamma/'.squad3/cache',gamma/'cache') if (p/name).is_file()),None)
                require(archive, f'Missing cached archive {name}')
                check(archive,sha)
                archives.append(archive)
            atmos = next(a for a in archives if a.name.startswith('Atmospherics_'))
            option = 'Feature Grass Instancing Support - Hashed Alpha'
            seven = shutil.which('7z.exe') or r'C:\Program Files\7-Zip\7z.exe'
            subprocess.run([seven,'x',atmos,option+'\\*','-o'+str(tmp),'-bso0'],check=True)
            require(sum(p.is_file() for p in (tmp/option/'gamedata').rglob('*'))==15, 'Wrong grass option')
            # Root coop is frozen for launchers that still poll main.
            for sub in ('gamedata/configs','gamedata/scripts'):
                copy_tree(plugin,sub,out,seen,False)
            layers = [tmp/option,work/'overlay',stage/'gamma',stage,*mods,stage/'Anomaly',base]
        for layer in layers:
            for sub in ('gamedata','db','appdata'):
                if layer==base and sub=='appdata' and not peer:
                    continue
                copy_tree(layer,sub,out,seen,link_assets)
        for name in ('fsgame.ltx','default-44100.mhr','default-48000.mhr','changes151to152.txt','changes152to153.txt','DO_NOT_INSTALL_OLD_ADDONS'):
            shutil.copyfile(base/name,out/name)
        for p in (base/'bin').rglob('*'):
            if p.is_file() and (p.suffix.lower()=='.dll' or p.name=='alsoft.ini' or 'licenses' in p.parts):
                dst = out/p.relative_to(base)
                dst.parent.mkdir(exist_ok=True,parents=True)
                shutil.copyfile(p,dst)
        shutil.copytree(stage/'Anomaly/bin',out/'bin',dirs_exist_ok=True)
        for sub in ('logs','screenshots','savedgames'):
            (out/'appdata'/sub).mkdir(exist_ok=True,parents=True)
        user = (base/'appdata/user.ltx').read_bytes()
        user = re.sub(rb'(?m)^xrr_[^\r\n]*\r?\n?',b'',user)
        user += b'\r\nxrr_host_session off\r\nxrr_host_steam off\r\nxrr_host_lan_port 27015\r\nxrr_max_players 4\r\nxrr_friendly_fire off\r\nxrr_allow_peer_save_load off\r\nxrr_rescue on\r\nxrr_rescue_medkit on\r\nxrr_party_fast_travel on\r\n'
        if os.environ.get('SQUAD_MT_ROOT') and not peer:
            user += f'xrr_player_name Stalker_{secrets.token_hex(3)}\r\n'.encode('ascii')
        else:
            user += b'xrr_player_name Player\r\n'
        (out/'appdata/user.ltx').write_bytes(user)
        verify_game(out)
        out.rename(target)
    print(target, len(seen), 'data files')

def verify_game(game):
    check(game/'bin/AnomalyDX11AVX.exe', digest(stage/'Anomaly/bin/AnomalyDX11AVX.exe'))
    for rel, sha in pins['ai'].items():
        check(game/'gamedata/scripts'/rel,sha)
    for sub in ('gamedata/scripts','gamedata/configs'):
        for p in (plugin/sub).rglob('*'):
            if p.is_file():
                check(game/p.relative_to(plugin),digest(p))
    shaders = game/'gamedata/shaders/r3'
    for name, token in [('distort.s',b'$user$scene_aa'),('postprocess.s',b'$user$scene_final')]:
        require(token in (shaders/name).read_bytes(),f'Legacy shader: {name}')
    for name in ['models_lfo_light_dot_weapons.s','models_reflex_reticle.s','models_reflex_reticle_3db.s',
                 'models_reflex_reticle_simple.s','models_reflex_reticle_simple_3db.s','pda_overlay.s']:
        require(b'afterupscaling' in (shaders/name).read_bytes(),f'Legacy shader: {name}')
    require(b'ATMOS_GRASS_HEMI_SCALE' not in (shaders/'deffer_intancing_grass.ps').read_bytes(),'Wrong grass version')
    print('Verified engine, plugin, AI scripts, and SSS 24 render targets')

def qa(game, restore):
    runner = game/'gamedata/scripts/modxml_xrr_test.script'
    config = game/'gamedata/configs/axr_options.ltx'
    saved = work/'logs'/(game.name+'-before-qa.ltx')
    if restore:
        if saved.exists():
            if runner.exists():
                runner.replace(work/'logs'/(game.name+'-runner.script'))
            saved.replace(config)
        return
    require(not runner.exists() and not saved.exists(), 'Finish previous test with clean-qa first')
    script = (engine/'tools/xrr_test/modxml_xrr_test.script').read_text('utf8')
    start = script.index('    local save = SAVE or (loaded and loaded.save)')
    end = script.index('\nend',start)
    script = script[:start]+(tools/'new-character.lua').read_text('utf8')+script[end:]
    script = script.replace('local function start_role()', 'local function start_role()\n    if level.name()=="fake_start" then return end')
    for role in ('host','peer','menu'):
        fs = (game/'fsgame.ltx').read_bytes().replace(b'appdata\\',f'qa-{role}\\'.encode(),1)
        require(f'qa-{role}\\'.encode() in fs,'No private appdata mapping')
        (game/f'qa-{role}.ltx').write_bytes(fs)
        private = game/f'qa-{role}'
        for sub in ('logs','screenshots','savedgames'):
            (private/sub).mkdir(exist_ok=True,parents=True)
        user = (game/'appdata/user.ltx').read_bytes()
        options = dict(renderer='renderer_r4',rs_screenmode='windowed',vid_mode='1280x720',g_always_active='on',
            r_screenshot_mode='png',r3_msaa='st_opt_off',keypress_on_start='off',log_timestamps='1',
            snd_volume_eff='0',snd_volume_music='0',xrr_host_steam='off',xrr_host_lan_port='28746',
            xrr_host_session='on' if role=='host' else 'off',xrr_player_name='Test_'+role)
        for key,value in options.items():
            user = re.sub(b'(?m)^'+key.encode()+b' [^\r\n]*',b'',user)
            user += f'\r\n{key} {value}'.encode()
        (private/'qa.ltx').write_bytes(user+b'\r\n')
    shutil.copyfile(config,saved)
    runner.write_text(script,'utf8')

if __name__=='__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('mode', choices=['game','peer','qa','clean-qa','verify'])
    parser.add_argument('--gamma',type=Path)
    parser.add_argument('--copy',action='store_true')
    args = parser.parse_args()
    if args.mode in ('game','peer'):
        build(args.gamma,args.mode=='peer',not args.copy)
    else:
        for game in (work/'Game',work/'Peer'):
            if game.name=='Peer' and not game.exists():
                continue
            if args.mode=='verify':
                verify_game(game)
            else:
                qa(game,args.mode=='clean-qa')
