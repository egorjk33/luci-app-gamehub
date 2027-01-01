"""Reproducible, offline bundle. Includes only the program and the public gateway key."""
from pathlib import Path
import argparse, base64, gzip, hashlib, io, os, subprocess, tarfile
base=Path(__file__).resolve().parent
def read(name): return (base/name).read_text(encoding="utf-8")
parser=argparse.ArgumentParser()
parser.add_argument('--lab',action='store_true',help='x86-64 OpenWrt VM only')
lab=parser.parse_args().lab
out=base/'dist'/('Lab.ps1' if lab else 'GameHub-Premium-1.2.ps1')
out.parent.mkdir(exist_ok=True)
client=out.with_suffix('.bin')
arch='amd64' if lab else 'mipsle'
subprocess.run(['go','build','-trimpath','-buildvcs=false','-ldflags=-s -w','-o',str(client),'.'],
    env=dict(os.environ,GOOS='linux',CGO_ENABLED='0',GOARCH=arch,GOMIPS='softfloat',GOPROXY='off',GOTOOLCHAIN='local'),
    cwd=base/'premium',check=True)
parts={k:read(k) for k in ['panel.js','rpc.uc','acl.json','apply.sh']}
assert parts['panel.js'].count('/*PREMIUM*/')==1 and parts['rpc.uc'].count('function save(')==1
parts['panel.js']=parts['panel.js'].replace('/*PREMIUM*/',read('premium.js'))
parts['normalize.uc']=parts['rpc.uc'].split('function premiumState(')[0]+read('normalize.uc')
parts['amz']=client.read_bytes()
buf=io.BytesIO()
with tarfile.open(fileobj=buf,mode='w',format=tarfile.GNU_FORMAT) as tar:
    for name,value in parts.items():
        binary=value if isinstance(value,bytes) else value.encode()
        info=tarfile.TarInfo(name)
        info.mode=0o600
        info.size=len(binary)
        tar.addfile(info, io.BytesIO(binary))
packed=gzip.compress(buf.getvalue(),mtime=0)
body=read('install.sh').replace('@DATA@',base64.encodebytes(packed).decode().rstrip()).replace('@HASH@',hashlib.sha256(packed).hexdigest()).replace('@ARCH@','x86_64' if lab else 'mipsel_24kc')
ps=read('setup.ps1').replace('@SCRIPT@',body.rstrip())
license_text=(base/'LICENSE' if (base/'LICENSE').exists() else base.parent.parent/'LICENSE').read_text('ascii')
license_text+='\nGo standard library and runtime\n'+read('premium/GO-LICENSE')
assert '#>' not in license_text
ps='<#\nGame Hub Premium add-on. SPDX-License-Identifier: GPL-3.0-only\nSources: GameHub-1.3.3-Portable.zip\n'+license_text+'\n#>\n'+ps
assert ps.isascii() and ps.count("\n'@")==1
out.write_bytes(ps.replace('\n','\r\n').encode())
print(out.name,hashlib.sha256(out.read_bytes()).hexdigest())
