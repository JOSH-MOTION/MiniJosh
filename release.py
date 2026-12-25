#!/usr/bin/env python3
"""Makes a release: python3 release.py <version> "<what's new>"  (run from the repo folder)"""
import hashlib, pathlib, re, shutil, sys, zipfile
v, note = int(sys.argv[1]), ' '.join(sys.argv[2].split())
root = pathlib.Path(__file__).parent
def sub(p, pat, new):
    b = (root/p).read_bytes().decode()
    s, n = re.subn(pat, new, b); assert n == 1, p
    (root/p).write_bytes(s.encode())
sub('mac/Info.plist', r'(<key>CFBundleVersion</key><string>)\d+', rf'\g<1>{v}')
sub('mac/Info.plist', r'(<key>CFBundleShortVersionString</key><string>)[\d.]+', rf'\g<1>{v}.0')
sub('windows/Sources/Core.cs', r'(const int Mine = )\d+', rf'\g<1>{v}')
(root/'downloads').mkdir(exist_ok=True)
def pack(src, inner, name):
    out = root/'downloads'/name
    with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as z:
        for f in sorted((root/src).rglob('*')):
            if f.is_file() and f.name not in ('build.log', '.DS_Store'):
                i = zipfile.ZipInfo(f'{inner}/{f.relative_to(root/src).as_posix()}', (2026, 1, 1, 0, 0, 0))
                i.external_attr = (0o755 if f.suffix == '.command' else 0o644) << 16 | 0x80000000
                i.create_system = 3; i.compress_type = zipfile.ZIP_DEFLATED
                z.writestr(i, f.read_bytes())
    # Its own name for the updater, so nobody is handed an older copy kept by GitHub's servers.
    # The version before stays too: for a few minutes some people are still told about that one.
    for old in (root/'downloads').glob(name[:-4] + '-[0-9]*.zip'):
        if int(old.stem.rsplit('-', 1)[1]) < v - 1: old.unlink()
    shutil.copy(out, root/'downloads'/f'{name[:-4]}-{v}.zip')
    return hashlib.sha256(out.read_bytes()).hexdigest()
m = pack('mac', 'Mini Josh', 'Mini-Josh.zip'); w = pack('windows', 'Mini Josh Windows', 'Mini-Josh-Windows.zip')
(root/'version.txt').write_text(f'version={v}\nnote={note}\nmac={m}\nwindows={w}\n')
print('version', v, 'ready')
