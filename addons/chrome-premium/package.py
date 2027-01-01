"""Create a directly loadable Chrome folder without keys or build tools."""
import json
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED

root = Path(__file__).resolve().parent
ext = root / 'extension'
manifest = json.loads((ext / 'manifest.json').read_text(encoding='utf-8'))
assert manifest['host_permissions'] == ['http://127.0.0.1/*', 'https://192.168.1.1/*', 'http://192.168.1.1/*']
files = ['manifest.json', 'worker.js', 'popup.html', 'popup.css', 'popup.js', 'icon.svg',
         *manifest['icons'].values()]
dest = root / 'dist' / 'GameHub-Bridge.zip'
dest.parent.mkdir(exist_ok=True)
with ZipFile(dest, 'w', compression=ZIP_DEFLATED) as z:
    for name in files:
        z.write(ext / name, 'GameHub-Bridge/' + name)
    z.write(root / 'README.md', 'GameHub-Bridge/README.md')
    z.write(root.parents[1] / 'LICENSE', 'GameHub-Bridge/LICENSE')
print(dest)
