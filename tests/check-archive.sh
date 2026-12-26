#!/bin/bash
# Local ZIP round trip inspired by Jayson Virissimo's dxhr-mac-launcher/launcher/release.sh.
set -euo pipefail
app=${1:?Pass a built Mac32 Game Launcher.app}
name="Mac32 Game Launcher.app"
[[ "${app##*/}" == "$name" && -d "$app" && ! -L "$app" ]]
codesign --verify --deep --strict "$app"
work=$(mktemp -d "${TMPDIR:-/tmp}/mac32-archive.XXXXXX")
trap 'rm -rf "$work"' EXIT
ditto -c -k --norsrc --noextattr --noqtn --keepParent "$app" "$work/Launcher.zip"
ditto -x -k "$work/Launcher.zip" "$work/check"
copy="$work/check/$name"
codesign --verify --deep --strict "$copy"
diff -qr "$app" "$copy"
/usr/bin/python3 - "$copy/Contents" <<'PY'
import hashlib, json, pathlib, sys

root = pathlib.Path(sys.argv[1])
for name in ('MacOS/Mac32GameLauncher', 'Helpers/game_loader', 'Resources/Source/hl2_osx', 'Resources/LICENSE-LLVM.txt',
             'Resources/COPYING', 'Resources/NOTICE', 'Resources/mac32-third-party.md',
             'Resources/LICENSE-Steamworks.NET.txt', 'Resources/LICENSE-MacLauncher.txt',
             'Resources/CivilizationIV/LICENSE-Python-2.6.txt'):
    if not (root / name).stat().st_size:
        sys.exit('Empty file: ' + name)
for folder, manifest in [('Helpers', 'Resources'), ('Resources/CivilizationIV', 'Resources/CivilizationIV'),
                         ('Resources/NestedCGL', 'Resources/NestedCGL')]:
    payload = json.loads((root / manifest / 'mac32-runtime.json').read_text())
    records = payload['files']
    if folder == 'Helpers':
        name = 'Source/hl2_osx'
        data = (root / manifest / name).read_bytes()
        if payload.get('source') != {'relativePath': name, 'bytes': len(data), 'sha256': hashlib.sha256(data).hexdigest()}:
            sys.exit('Source entry mismatch')
    if len({r['relativePath'] for r in records}) != 5:
        sys.exit('Incomplete runtime manifest')
    for r in records:
        data = (root / folder / 'Mac32.app' / r['relativePath']).read_bytes()
        if len(data) != r['bytes'] or hashlib.sha256(data).hexdigest() != r['sha256']:
            sys.exit('Runtime mismatch: ' + r['relativePath'])
# Python.org's unmodified Python 2.6 distribution contains its own build paths.
for f in root.rglob('*'):
    if f.is_file():
        data = f.read_bytes()
        if any(token in data for token in (str(pathlib.Path.home()).encode() + b'/',
                                            b'/private/var/folders/', b'/tmp/mac-game-runtime.')):
            sys.exit('Local build path in ' + str(f.relative_to(root)))
print('ZIP matches the signed app. Runtime digests, notices and local path checks passed.')
PY
