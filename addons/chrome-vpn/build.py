"""Pack one OpenWrt binary and an unpacked MV3 extension in one Windows installer."""

import argparse
import base64
import gzip
import hashlib
import io
import json
import os
import subprocess
import zipfile
from pathlib import Path

base = Path(__file__).resolve().parent


def read(name):
    return (base / name).read_text(encoding="utf-8")


def b64(data):
    return base64.encodebytes(data).decode("ascii").rstrip()


def digest(data):
    return hashlib.sha256(data).hexdigest()


dest = base / "dist"
dest.mkdir(exist_ok=True)
parser = argparse.ArgumentParser()
parser.add_argument("--lab", action="store_true", help="OpenWrt x86_64 VM only")
parser.add_argument(
    "--bridge", action="store_true", help="Include desktop and router modes"
)
args = parser.parse_args()
lab = args.lab
bridge = args.bridge
extension = (base.parent / "chrome-premium" if bridge else base) / "extension"
stem = "Chrome-Lab" if lab else "GameHub-Chrome"
if bridge:
    stem = "Bridge-Lab" if lab else "GameHub-Bridge"
binary = dest / (stem + ".bin")
subprocess.run(
    [
        "go",
        "build",
        "-trimpath",
        "-buildvcs=false",
        "-ldflags=-s -w",
        "-o",
        str(binary),
        ".",
    ],
    cwd=base / "router",
    check=True,
    env=dict(
        os.environ,
        GOOS="linux",
        CGO_ENABLED="0",
        GOARCH="amd64" if lab else "mipsle",
        GOMIPS="softfloat",
        GOPROXY="off",
        GOTOOLCHAIN="local",
    ),
)
data = binary.read_bytes()
script = (
    read("router/install.sh")
    .replace("@SERVICE@", read("router/service").rstrip())
    .replace("@ARCH@", "x86_64" if lab else "mipsel_24kc")
    .replace("@HASH@", digest(data))
    .replace("@BINARY@", b64(gzip.compress(data, mtime=0)))
)
if lab:
    for action in ("install", "check", "remove"):
        (dest / ("lab-" + action)).write_bytes(
            script.replace("__ACTION__", action).encode("ascii")
        )
if not (base / "setup.ps1").exists() and lab:
    raise SystemExit(0)
items = [
    "manifest.json",
    "worker.js",
    "popup.js",
    "popup.css",
    "popup.html",
    "icon16.png",
    "icon32.png",
    "icon48.png",
    "icon128.png",
]
manifest = json.loads((extension / "manifest.json").read_text(encoding="utf-8"))
permissions = {"proxy", "privacy", "storage"} | ({"alarms", "scripting"} if bridge else set())
assert (
    manifest["manifest_version"] == 3
    and set(manifest["permissions"]) == permissions
    and manifest.get("host_permissions", [])
    == (["http://127.0.0.1/*", "https://192.168.1.1/*", "http://192.168.1.1/*"] if bridge else [])
)
buf = io.BytesIO()
with zipfile.ZipFile(buf, "w", compression=zipfile.ZIP_DEFLATED) as z:
    for name in items:
        z.writestr(
            zipfile.ZipInfo(name, date_time=(2026, 1, 1, 0, 0, 0)),
            (extension / name).read_bytes(),
            compress_type=zipfile.ZIP_DEFLATED,
        )
zipdata = buf.getvalue()
wrapper = (
    read("setup.ps1")
    .replace("@DUAL@", "$true" if bridge else "$false")
    .replace("@SCRIPT@", script.rstrip())
    .replace("@EXT@", b64(zipdata))
    .replace("@ZIPHASH@", digest(zipdata))
)
license_path = (
    base / "LICENSE" if (base / "LICENSE").exists() else base.parent.parent / "LICENSE"
)
licenses = (
    license_path.read_text("ascii")
    + "\nGo standard library and runtime\n"
    + read("router/GO-LICENSE")
)
assert "#>" not in licenses
ps = (
    "<#\nGame Hub Chrome VPN. SPDX-License-Identifier: GPL-3.0-only\nSources: GameHub-1.3.3-Portable.zip\n"
    + licenses
    + "\n#>\n"
    + wrapper
)
out = dest / (stem + ".ps1")
out.write_bytes(ps.replace("\n", "\r\n").encode("utf-8-sig"))
print(out.name, digest(out.read_bytes()))
