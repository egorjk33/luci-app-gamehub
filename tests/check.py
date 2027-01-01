"""Offline regression tests. No connections or router commands."""
import base64
import hashlib
import io
import json
from pathlib import Path, PurePosixPath
import subprocess as sp
import sys
import tarfile
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
ROUTER = ROOT / 'src/router'
SHARE = ROUTER / 'share'


class PortableTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        sp.run([sys.executable, ROOT / 'build.py'], check=True)
        cls.script = (ROOT / 'dist/OpenWrt-GameHub-1.3.3-Portable.ps1').read_text('ascii')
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

    def render_gt(self, choice='rotate', endpoint='auto'):
        # Run only the two pure generators in a private, empty directory.
        game = (ROUTER/'game').read_text()
        functions = game[game.index('write_config() {'):game.index('run=/var/run/')]
        with tempfile.TemporaryDirectory() as work:
            runner = functions + '\npc=10.10.0.5 lan=br-lan wan=wan choice="$1" endpoint="$2"\nwrite_config\nemit_rules'
            rules = sp.check_output(['sh','-eu','-c',runner,'gt',choice,endpoint],cwd=work,text=True)
            return json.loads((Path(work)/'config.json').read_text()), rules

    def test_gt_bindings(self):
        conf, rules = self.render_gt()
        self.assertEqual(len(conf['inbounds']),4)
        self.assertEqual([o['tag'] for o in conf['outbounds']], ['GT1','GT2','GT3','GT4'])
        self.assertEqual([(o['udp_repeats'],o['udp_out_range']) for o in conf['outbounds']],
                         [(1,'1-2'),(5,'1-2'),(5,'1-3'),(10,'1-4')])
        for n, inbound in enumerate(conf['inbounds'],1):
            self.assertEqual(inbound['listen'],'127.0.0.1')
            self.assertEqual(inbound['listen_port'],42723+n)
            self.assertIn(f'tproxy to 127.0.0.1:{42723+n} ',rules)
            self.assertIn(dict(inbound=[inbound['tag']],outbound='GT'+str(n)),conf['route']['rules'])

    def test_gt_rotation(self):
        _, rules = self.render_gt()
        choose = rules.split('chain choose {')[1].split('chain watch {')[0]
        watch = rules.split('chain watch {')[1].split('chain answer {')[0]
        self.assertIn('ip saddr != 10.10.0.5 return',watch)
        self.assertIn('iifname != "br-lan" return',watch)
        for n in range(1,5):
            self.assertLess(watch.index(f'@pin{n} goto send{n}'),watch.index('udp length 520'))
            self.assertLess(choose.index(f'@win{n} goto select{n}'),choose.index('@next1'))
            select = rules.split(f'chain select{n} {{')[1].split(f'chain won{n} {{')[0]
            self.assertIn(f'update @next{n%4+1} {{ ip daddr . udp dport }}',select)
            self.assertIn(f'@recent goto won{n}',rules)
            self.assertIn('!= @warming',rules)
        _, manual = self.render_gt('GT3','11.22.33.2:27039')
        self.assertIn('chain choose {\ngoto select3\n}',manual)
        self.assertIn('ip daddr != 11.22.33.2 return',manual)
        self.assertIn('udp dport != 27039 return',manual)

    def test_direct_first(self):
        _, rules = self.render_gt('smart')
        direct = rules.split('chain send0 {')[1].split('chain select0 {')[0]
        self.assertNotIn('tproxy',direct)
        self.assertNotIn('meta mark set',direct)
        self.assertIn('update @pin0',direct)
        self.assertIn('type filter hook forward',rules)
        self.assertIn('iifname "wan" oifname "br-lan" ip daddr 10.10.0.5',rules)
        self.assertIn('set grace { typeof ip daddr . udp dport; flags dynamic,timeout; timeout 3s',rules)
        choose = rules.split('chain choose {')[1].split('chain watch {')[0]
        self.assertIn('@healthy goto select0',choose)
        self.assertTrue(choose.strip().endswith('goto select0\n}'))
        for n in range(5):
            self.assertIn(f'@cur{n} ip daddr . udp dport @grace goto select{n}',choose)
            self.assertIn(f'@cur{n} goto select{(n+1)%5}',choose)
        _,manual=self.render_gt('smart','11.22.33.2:27039')
        self.assertIn('udp dport != 27039 return',manual)
        self.assertIn('!= @talking goto choose',manual)

    def test_maintenance(self):
        self.assertIn("'Upgrade','Rollback'",self.script)
        self.assertNotIn('@UPGRADE@',self.body)
        self.assertIn('sha256sum -c "$patch/old.sha"',self.body)
        self.assertIn('gt_api 1.3.3',self.body)
        self.assertIn('gt_api 1.3.1',self.body)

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
