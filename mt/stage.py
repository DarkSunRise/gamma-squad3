"""Recreate only the allowlisted MT runtime from the two public xrRazom ZIPs."""
import ctypes as c
import json
from pathlib import Path
import sys
import tempfile
from zipfile import ZipFile

from verify import tools, work, check, pins

EXE = 'Anomaly/bin/AnomalyDX11AVX.exe'


def convert(blob, mode):
    if mode == 'crlf':
        return blob.replace(b'\r\n', b'\n').replace(b'\n', b'\r\n')
    if mode != 'raw':
        raise ValueError('Bad conversion')
    return blob


def restore(slim, source):
    info = json.loads((tools/'runtime.json').read_text('utf8'))
    if info['commit'] != pins['xrRazom']:
        raise ValueError('Unsupported commit')
    target = work/'engine/_build/_stage'
    files = info['files']
    def verify(folder):
        actual = {f.relative_to(folder).as_posix() for f in folder.rglob('*') if f.is_file()}
        if actual != set(files):
            raise ValueError('Unexpected MT files. Use a new folder.')
        for path, record in files.items():
            check(folder/path, record[0])
    if target.exists():
        verify(target)
        return
    target.parent.mkdir(parents=True, exist_ok=True)
    patches = [tools/f'engine-{i}.delta' for i in range(2)]
    for patch, sha in zip(patches, info['deltas'], strict=True):
        check(patch, sha)
    with tempfile.TemporaryDirectory(dir=target.parent) as tmp:
        stage = Path(tmp)/'runtime'
        with ZipFile(slim) as base, ZipFile(source) as src:
            for name, (_, archive, member, mode) in files.items():
                dst = stage/name
                if not dst.resolve().is_relative_to(stage.resolve()) or ':' in name:
                    raise ValueError('Invalid MT destination')
                dst.parent.mkdir(parents=True, exist_ok=True)
                if name == EXE:
                    original = Path(tmp)/'base.exe'
                    before = base.read(EXE)
                    original.write_bytes(before)
                    check(original, info['original'])
                    apply = c.WinDLL('msdelta', use_last_error=True).ApplyDeltaW
                    apply.argtypes = [c.c_int64, c.c_wchar_p, c.c_wchar_p, c.c_wchar_p]
                    with dst.open('xb') as out:
                        for i, patch in enumerate(patches):
                            original.write_bytes(before[i*len(before)//2:(i+1)*len(before)//2])
                            part = Path(tmp)/f'part-{i}.bin'
                            if not apply(0, str(original), str(patch), str(part)):
                                raise c.WinError(c.get_last_error())
                            out.write(part.read_bytes())
                else:
                    data = (base if archive == 'slim' else src).read(member)
                    dst.write_bytes(convert(data, mode))
        verify(stage)
        stage.rename(target)
    print(f'Verified {len(files)} MT files')


if __name__ == '__main__':
    restore(*sys.argv[1:])
