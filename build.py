"""Reproducible, offline packaging. Run python3 build.py from the project directory."""
import base64, hashlib, io, tarfile, gzip
from pathlib import Path
src=Path(__file__).resolve().parent/'src'
files={'router/game':'usr/libexec/gamehub','router/media':'usr/libexec/gamehub-media','router/update':'usr/libexec/gamehub-update','luci/rpc':'usr/share/rpcd/ucode/gamehub','luci/view.js':'www/luci-static/resources/view/gamehub.js','luci/menu.json':'usr/share/luci/menu.d/luci-app-gamehub.json','luci/acl.json':'usr/share/rpcd/acl.d/luci-app-gamehub.json'}
s=src/'router/share'
for p in sorted(s.rglob('*')):
    if p.is_file():files[str(p.relative_to(src).as_posix())]='usr/share/gamehub131/'+p.relative_to(s).as_posix()
buf=io.BytesIO()
def add(t,d,b):
    f=tarfile.TarInfo(d)
    f.size=len(b);f.mode=0o755 if d.startswith('usr/libexec/') else 0o644
    t.addfile(f,io.BytesIO(b))
sha=lambda b:hashlib.sha256(b).hexdigest()
with tarfile.open(fileobj=buf,mode='w',format=tarfile.GNU_FORMAT) as t:
    checks=''
    for p,d in files.items():
        b=(src/p).read_bytes()
        add(t,d,b);checks+=sha(b)+'  '+d+'\n'
    add(t,'data.sha',checks.encode())
data=gzip.compress(buf.getvalue(),compresslevel=9,mtime=0)
body=(src/'install.sh').read_text().replace('@UPGRADE@',(src/'upgrade.sh').read_text()).replace('@ARCH@',(src/'router/arch.sh').read_text()).replace('@SHA@',sha(data)).replace('@DATA@',base64.encodebytes(data).decode().strip())
ps=(src/'installer.ps1').read_text().replace('@SHELL@',body.rstrip())
# The stand-alone release includes license notices and a link to corresponding source.
notices = [
    "Game Hub 1.3.3 Portable | Copyright (C) 2026 egorjk33",
    "SPDX-License-Identifier: GPL-3.0-only",
    "This program comes with ABSOLUTELY NO WARRANTY.",
    "Corresponding source and build scripts:",
    "GameHub-1.3.3-Portable.zip (accompanying source archive)",
    "Third-party downloads are separately licensed. Review before installing:",
    "https://github.com/Dushnilin/tachyon-core/blob/v0.7.7/LICENSE",
    "See THIRD_PARTY.md in the source archive.",
    "Adapted Flowseal assets:",
    (src.parent/'LICENSES/Flowseal-MIT.txt').read_text('ascii'),
    (src.parent/'LICENSE').read_text('ascii')
]
license_text = '\n'.join(notices)
assert '#>' not in license_text
ps = '<#\n' + license_text + '#>\n' + ps
assert ps.count("\n'@")==1 and ps.isascii()
out=src.parent/'dist/OpenWrt-GameHub-1.3.3-Portable.ps1'
out.parent.mkdir(exist_ok=True)
out.write_bytes(ps.replace('\n','\r\n').encode('ascii'))
print(out.name,sha(out.read_bytes()))
