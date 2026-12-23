"""Rebuild the player ZIP of an earlier launcher from this checkout, when the tested engine did not change."""
import argparse
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED
from verify import repo, digest

ap = argparse.ArgumentParser()
ap.add_argument('previous', type=Path, help='player.zip of the last release')
ap.add_argument('output', type=Path)
a = ap.parse_args()
with ZipFile(a.previous) as old, ZipFile(a.output, 'x', ZIP_DEFLATED, compresslevel=7) as new:
    for member in old.infolist():
        source = repo/('mt/PLAY-MT.txt' if member.filename == 'PLAY-MT.txt' else member.filename)
        generated = member.filename == 'mt/runtime.json' or member.filename.startswith('mt/engine-')
        blob = old.read(member) if generated else source.read_bytes()
        if blob != old.read(member):
            print('changed', member.filename)
        new.writestr(member.filename, blob)
print(a.output, digest(a.output))
