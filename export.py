"""Build the shareable ZIP and a lossless, searchable ChatGPT project source."""
import base64
import hashlib
from pathlib import Path
import re
import subprocess
import sys
import zipfile

root = Path(__file__).resolve().parent
out = root / 'dist'
ps = 'dist/OpenWrt-GameHub-1.3.3-Portable.ps1'
stamp = 'GameHub-1.3.3'
header = re.compile(r'^===== GAMEHUB FILE (\S+) (utf8|crlf|base64) ([a-f0-9]{64}) =====\n', re.M)
end = '\n===== END GAMEHUB FILE =====\n'
sha = lambda b: hashlib.sha256(b).hexdigest()


def sources():
    for name in ['README.md', 'README.en.md', 'LICENSE', 'THIRD_PARTY.md', 'CHANGELOG.md', 'CONTRIBUTING.md', 'SECURITY.md', 'build.py', 'export.py', '.gitignore', '.gitattributes']:
        yield name
    for folder in ['src', 'tests', 'docs', 'LICENSES', '.github']:
        for path in sorted((root / folder).rglob('*')):
            if not path.is_file() or '__pycache__' in path.parts or path.suffix == '.pyc':
                continue
            if path.is_symlink() or not path.resolve().is_relative_to(root / folder):
                raise ValueError(f'Unexpected symlink: {path}')
            yield path.relative_to(root).as_posix()
    # Include only explicitly listed add-on sources, never local profiles or caches.
    yield 'addons/FILES'
    for name in (root / 'addons/FILES').read_text('utf-8').splitlines():
        path=root/name
        if not path.is_file() or path.is_symlink() or not path.resolve().is_relative_to(root/'addons'):
            raise ValueError(f'Unexpected add-on path: {name}')
        yield name
    yield ps


def block(name, raw):
    kind = 'utf8'
    try:
        text = raw.decode('utf-8')
        if any(ord(c) < 32 and c not in '\n\r\t' for c in text) or end in text or header.search(text):
            raise ValueError()
        if '\r' in text:
            kind = 'crlf'
            text = text.replace('\r\n', '\n')
            if '\r' in text or text.replace('\n', '\r\n').encode() != raw:
                raise ValueError()
    except ValueError:
        kind, text = 'base64', base64.encodebytes(raw).decode().rstrip('\n')
    return f'===== GAMEHUB FILE {name} {kind} {sha(raw)} =====\n{text}{end}'


def restore(text):
    """Parse into memory without writing or executing any of the extracted files."""
    result = {}
    for match in header.finditer(text):
        name, kind, expected = match.groups()
        data = text[match.end():text.index(end, match.end())]
        if kind == 'crlf':
            data = data.replace('\n', '\r\n')
        raw = base64.b64decode(data) if kind == 'base64' else data.encode()
        if sha(raw) != expected or name in result:
            raise ValueError(f'Invalid record: {name}')
        result[name] = raw
    return result


def main():
    subprocess.run([sys.executable, root / 'build.py'], check=True)
    records = {name: (root / name).read_bytes() for name in sources()}
    zpath = out / (stamp + '-Portable.zip')
    tpath = out / (stamp + '-Project.txt')
    with zipfile.ZipFile(zpath, 'w') as archive:
        for name, raw in records.items():
            entry = zipfile.ZipInfo('GameHub/' + name)
            entry.external_attr = 0o100644 << 16
            archive.writestr(entry, raw, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
    with zipfile.ZipFile(zpath) as archive:
        assert archive.testzip() is None
        assert {k.removeprefix('GameHub/'): archive.read(k) for k in archive.namelist()} == records
    intro = f"""Game Hub 1.3.3 Portable для OpenWrt
Полный снимок проекта для вкладки «Проекты» в ChatGPT. Начни с README.md.
Внутри {len(records)} файлов. Исходный код, тесты, инструкции и собранный установщик сохранены вместе.
Установщик Windows — {ps}
Его SHA-256 — {sha(records[ps])}
Этот TXT служит для хранения и чтения. Для запуска используется только извлечённый файл PS1.

Формат каждого блока — путь, кодировка и SHA-256 исходных байтов.
Содержимое начинается после перевода строки заголовка GAMEHUB FILE и заканчивается перед
переводом строки непосредственно перед маркером END GAMEHUB FILE. В utf8 сохраняются LF,
в crlf нужно восстановить CRLF, в base64 — декодировать байты. Функция restore в export.py
читает снимок и возвращает все файлы в памяти после проверки SHA-256.

"""
    tpath.write_bytes((intro + '\n'.join(block(k,v) for k,v in records.items())).encode())
    assert restore(tpath.read_text('utf-8')) == records
    sums = ''.join(f'{sha(path.read_bytes())}  {path.name}\n' for path in (root / ps, zpath))
    (out / 'SHA256SUMS').write_bytes(sums.encode('ascii'))
    print(len(records), 'files. ZIP and TXT round-trip OK.')
    for path in [zpath, tpath]:
        print(path.name, path.stat().st_size, sha(path.read_bytes()))


if __name__ == '__main__':
    main()
