"""One SSH call and an in-place update of the existing unpacked ChromeBridge."""
import base64
import hashlib
import io
import json
from pathlib import Path
import subprocess
import sys
import zipfile

here = Path(__file__).resolve().parent
root = here.parents[1]
ext = here.parent / "chrome-premium/extension"
subprocess.run([sys.executable, root / "build.py"], check=True)
installer = (root / "dist/OpenWrt-GameHub-1.3.3-Portable.ps1").read_text("ascii")
notices = installer.split("#>", 1)[0]
body = installer.split("$body=@'\n", 1)[1].split("\n'@", 1)[0]
for option in ["__CLIENT__", "__LAN__", "__WAN__", "__STORE__"]:
    body = body.replace(option, "auto")
shell = (here / "apply.sh").read_text("ascii").replace("@BODY@", body).rstrip()
template = (here.parent / "chrome-vpn/setup.ps1").read_text()
client = template[template.index("$bridge=@DUAL@"):template.index("function Update-Shortcut")]
manifest = json.loads((ext / "manifest.json").read_text())
assert manifest["version"] == "1.2.0"
assert manifest["host_permissions"] == ["http://127.0.0.1/*","https://192.168.1.1/*","http://192.168.1.1/*"]
buf = io.BytesIO()
with zipfile.ZipFile(buf, "w") as z:
    for name in ["manifest.json","worker.js","popup.js","popup.css","popup.html",*manifest["icons"].values()]:
        z.writestr(zipfile.ZipInfo(name), (ext / name).read_bytes(), compress_type=zipfile.ZIP_DEFLATED)
data = buf.getvalue()
client = (client.replace("@DUAL@", "$true").replace("@EXT@", base64.encodebytes(data).decode().strip())
          .replace("@ZIPHASH@", hashlib.sha256(data).hexdigest()))
wrapper = (here / "update.ps1").read_text().replace("@EXTENSION@", client).replace("@SHELL@", shell)
text = notices + "#>\n" + wrapper
assert text.isascii() and text.count("\n'@") == 2
out = root / "dist/GameHub-1.3.3-Update.ps1"
out.write_bytes(text.replace("\n","\r\n").encode("ascii"))
print(out.name, hashlib.sha256(out.read_bytes()).hexdigest())
