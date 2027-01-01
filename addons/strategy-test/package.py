"""Create an ASCII PS 5.1 SSH installer with deterministic add-on contents."""
import base64, gzip, hashlib, io, tarfile, os
from pathlib import Path
os.chdir(Path(__file__).resolve().parent)
setup=Path('setup.sh').read_text()
items=setup.split("items='")[1].split("'")[0].split()
buf=io.BytesIO()
with tarfile.open(fileobj=buf,mode='w',format=tarfile.USTAR_FORMAT) as tar:
    for src,dst in zip(['worker','rpc','acl.json','menu.json','view.js'],items,strict=True):
        t=tarfile.TarInfo(dst)
        data=Path(src).read_bytes()
        t.mode=0o755 if src=='worker' else 0o644
        t.size=len(data)
        tar.addfile(t,io.BytesIO(data))
b=gzip.compress(buf.getvalue(),mtime=0)
ps=Path('setup.ps1').read_text()
sh=setup.replace('@DATA@',base64.encodebytes(b).decode().strip()).replace('@SHA@',hashlib.sha256(b).hexdigest())
out=Path('dist')
out.mkdir(exist_ok=True)
(out/'GameHub-Strategy-Test.ps1').write_bytes(ps.replace('@SETUP@',sh).encode('ascii'))
