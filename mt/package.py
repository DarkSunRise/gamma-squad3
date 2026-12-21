"""Make a player ZIP from a tested stage, pinned GitHub ZIP and public Slim."""
import argparse
import ctypes as c
import hashlib
import json
from pathlib import Path
import tempfile
from zipfile import ZipFile, ZIP_DEFLATED
from stage import convert, EXE
from verify import repo, tools, check, digest, pins


class DeltaInput(c.Structure):
    _fields_ = [('start', c.c_void_p), ('size', c.c_size_t), ('edit', c.c_int)]


def package(stage, slim, source, output, game):
    stage=stage.resolve()
    check(repo/'versions.json', pins['versions_sha256'])
    versions = json.loads((repo/'versions.json').read_text('utf8'))
    check(slim, versions['slim'])
    expected = {p.relative_to(stage).as_posix():digest(p) for p in sorted(stage.rglob('*')) if p.is_file()}
    if len(expected) != 465 or expected['Anomaly/bin/GameNetworkingSockets.dll'] != pins['gns']:
        raise ValueError('Review the pinned stage for this release')
    index = {}
    for label, path in [('slim', slim), ('source', source)]:
        with ZipFile(path) as archive:
            for member in archive.infolist():
                if member.is_dir() or member.file_size > 64*1024**2:
                    continue
                if label == 'source' and not member.filename.split('/')[0].endswith(pins['xrRazom']):
                    raise ValueError('Source ZIP must be for the pinned commit')
                blob = archive.read(member)
                for mode in ('raw','crlf'):
                    if mode == 'crlf' and (b'\0' in blob or b'\n' not in blob):
                        continue
                    sha = hashlib.sha256(convert(blob,mode)).hexdigest()
                    index.setdefault(sha, [label,member.filename,mode])
    files = {path:[sha,*index[sha]] for path,sha in expected.items() if path != EXE}
    files[EXE] = [expected[EXE],'slim',EXE,'delta']
    # Only update stage files that actually win the GAMMA overlay order.
    managed = {}
    for path, sha in expected.items():
        relative = path.split('/', 1)[1] if path.startswith(('gamma/', 'Anomaly/')) else path
        if (game/relative).is_file() and digest(game/relative) == sha:
            managed[relative] = path
        elif not path.startswith('Anomaly/gamedata/'):
            raise ValueError(f'Tested game differs from stage: {relative}')
    if len(managed) != 448:
        raise ValueError('Review MT update paths against a clean prepared Game')
    include = ['Install-MT.cmd','Squad.ps1','versions.json','changes/X-Ray-License.txt',
               'lists/modlist.txt','lists/modpack_maker_list.txt','profile/modlist.txt',
               'mt/Install-MT.ps1','mt/Stage-MT.ps1','mt/Prepare.ps1','mt/Play-MT.cmd',
               'mt/verify.py','mt/prepare.py','mt/stage.py','mt/lock.json','mt/PLAY-MT.txt',
               'mt/Base.ps1','mt/Dependencies.ps1','mt/update.py']
    include += [entry['patch'] for entry in versions['overrides'] if not entry['target'].startswith('gamedata/shaders/')]
    include += [p.relative_to(repo).as_posix() for p in (tools/'coop').rglob('*')
                if p.is_file() and p.suffix in ('.script','.xml')]
    with tempfile.TemporaryDirectory(dir=output.resolve().parent) as tmp:
        original, target = Path(tmp)/'base.bin', Path(tmp)/'target.bin'
        with ZipFile(slim) as base:
            before = base.read(EXE)
        after = (stage/EXE).read_bytes()
        create = c.WinDLL('msdelta', use_last_error=True).CreateDeltaW
        create.argtypes = [c.c_int64]*3 + [c.c_wchar_p]*4 + [DeltaInput,c.c_void_p,c.c_uint32,c.c_wchar_p]
        # A single 38 MiB target fails with ERROR_INVALID_DATA in MSDelta.
        patches = []
        for i in range(2):
            original.write_bytes(before[i*len(before)//2:(i+1)*len(before)//2])
            target.write_bytes(after[i*len(after)//2:(i+1)*len(after)//2])
            patch = Path(tmp)/f'engine-{i}.delta'
            if not create(1,0,0,str(original),str(target),None,None,DeltaInput(),None,0,str(patch)):
                raise c.WinError(c.get_last_error())
            patches.append(patch)
        tree = hashlib.sha256(json.dumps(expected,sort_keys=True).encode()).hexdigest()
        manifest = dict(commit=pins['xrRazom'],source=digest(source),tree=tree,original=hashlib.sha256(before).hexdigest(),
                        deltas=[digest(p) for p in patches],files=files,managed=managed)
        with ZipFile(output,'x',ZIP_DEFLATED,compresslevel=7) as package_zip:
            for name in sorted(include):
                package_zip.write(repo/name,'PLAY-MT.txt' if name=='mt/PLAY-MT.txt' else name)
            for patch in patches:
                package_zip.write(patch,'mt/'+patch.name)
            package_zip.writestr('mt/runtime.json',json.dumps(manifest,sort_keys=True))
    print(output,output.stat().st_size,digest(output))


if __name__=='__main__':
    ap=argparse.ArgumentParser()
    for key in ('stage','slim','source','output','game'):
        ap.add_argument(key,type=Path)
    package(**vars(ap.parse_args()))
