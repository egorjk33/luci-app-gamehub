"""Offline regression tests. No connections or router commands."""
import base64
import hashlib
import io
import json
from pathlib import Path, PurePosixPath
import subprocess as sp
import sys
import tarfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
ROUTER = ROOT / 'src/router'
SHARE = ROUTER / 'share'


class PortableTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        sp.run([sys.executable, ROOT / 'build.py'], check=True)
        cls.script = (ROOT / 'dist/OpenWrt-GameHub-1.3.1-Portable.ps1').read_text('ascii')
        cls.body = cls.script.split("$body=@'\n", 1)[1].split("\n'@", 1)[0]

    def test_syntax(self):
        for name in ['game', 'media', 'update', 'arch.sh', 'share/platform', 'share/common']:
            sp.run(['sh', '-n', ROUTER / name], check=True)
        sp.run(['sh', '-n'], input=self.body.encode('ascii'), check=True)
        for name in ['acl.json', 'menu.json']:
            json.loads((ROOT / 'src/luci' / name).read_bytes())
        for token in ['@DATA@', '@SHA@', '@SHELL@', '@ARCH@']:
            self.assertNotIn(token, self.script)

    def test_manifest(self):
        encoded = self.body.split("<<'GHPACK'\n", 1)[1].split('\nGHPACK', 1)[0]
        data = base64.b64decode(''.join(encoded.splitlines()), validate=True)
        self.assertIn(hashlib.sha256(data).hexdigest(), self.body)
        actual = {}
        with tarfile.open(fileobj=io.BytesIO(data), mode='r:gz') as archive:
            for entry in archive:
                path = PurePosixPath(entry.name)
                self.assertFalse(path.is_absolute() or '..' in path.parts)
                self.assertTrue(entry.isfile())
                self.assertNotIn(entry.name, actual)
                content = archive.extractfile(entry).read()
                if entry.name == 'data.sha':
                    expected = {p: h for h, p in (line.split('  ', 1) for line in content.decode().splitlines())}
                else:
                    actual[entry.name] = hashlib.sha256(content).hexdigest()
                    if entry.name.startswith('usr/libexec/'):
                        self.assertEqual(entry.mode, 0o755)
        self.assertEqual(expected, actual)
        self.assertEqual(sum('/base/profiles/' in f for f in actual), 24)
        self.assertIn('www/luci-static/resources/view/gamehub.js', actual)

    def test_targets(self):
        targets = {}
        for row in (SHARE/'cores').read_text().splitlines():
            ta, za, digest, binary = row.split()
            targets[ta] = za
            for value in [digest, binary]:
                self.assertRegex(value, '^[0-9a-f]{64}$')
        self.assertEqual(len(targets), 8)
        cases = dict(mipsel_24kc='mipsel', mips_24kc='mips', arm_cortex_a='',
                     aarch64_cortex_a53='aarch64', armv6='armv6', i386_pentium4='i386_pentium4',
                     x86_64='x86_64', riscv64='riscv64', powerpc='', mips64el='', i386='')
        cases['arm_cortex-a7_neon-vfpv4'] = 'armv7'
        for abi, pair in cases.items():
            proc = sp.run(['sh', '-c', '. "$1"; archpair "$2"', 'check', ROUTER/'arch.sh', abi],
                          capture_output=True, text=True)
            if pair:
                self.assertEqual(proc.returncode, 0)
                self.assertEqual(proc.stdout.split(), [pair, targets[pair]])
            else:
                self.assertNotEqual(proc.returncode, 0)

    def test_input(self):
        for row, valid in [
            ('bolvan off none 1024-65535 1024-65535 - - -', True),
            ('alt11 udp loaded 1024-65535 3020,3100-3200 - - -', True),
            ('alt11 udp own 1024-65535 3020 192.0.2.0/24 - -', True),
            ('alt11 udp none 1024-65535 3020 - - -', False),
            ('alt11 udp own 1024-65535 3020 - - -', False),
            ('alt11 both any 65000-40 65536 - - -', False),
            ('alt11 both any 20 21 256.0.0.1 - -', False),
        ]:
            ok = sp.run(['awk','-f', SHARE/'params.awk'], input=(row+'\n').encode()).returncode == 0
            self.assertEqual(ok, valid, row)


if __name__ == '__main__':
    unittest.main()
