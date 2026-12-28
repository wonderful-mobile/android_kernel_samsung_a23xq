"""Assemble private SM-A236E recovery packages from verified raw images."""
import hashlib
import json
import sys
import zipfile
from pathlib import Path

here = Path(__file__).resolve().parent
sets = json.loads((here / 'images.json').read_text())
sizes = dict(vendor=1112350720, dtbo=8388608, vendor_boot=100663296, boot=100663296)
binary = 'META-INF/com/google/android/update-binary'


def sha(path):
    with path.open('rb') as f:
        return hashlib.file_digest(f, 'sha256').hexdigest()


def script(key):
    values = ['mode=' + key]
    for p, size in sizes.items():
        values += [f'{p}_size={size}', f'{p}_old={sets["restore"][p]}',
                   f'{p}_new={sets[key][p]}']
    return (here / 'install.sh').read_text().replace('# CONFIG', '\n'.join(values))


def build(root, dst, key):
    restore = key == 'restore'
    name = 'Restore-5.4' if restore else '6.1-Experimental-' + key
    package = dst / f'Wonderful-A23-0.9.5-{name}.zip'
    source = root / ('local54' if restore else 'local61')
    paths = {p: source / (p + '.img') for p in sizes}
    if restore:
        paths['boot'] = root / 'mock54/boot.img'
    else:
        paths['boot'] = root / 'migration-work' / ('mock' + key) / 'boot.img'
        paths['vendor'] = source / key / 'vendor.img'
    tmp = package.with_suffix('.partial')
    with zipfile.ZipFile(tmp, 'w', zipfile.ZIP_DEFLATED, compresslevel=1) as z:
        z.writestr(binary, script(key))
        z.writestr(binary.replace('update-binary', 'updater-script'), '# Shell installer\n')
        for part, path in paths.items():
            if path.stat().st_size != sizes[part] or sha(path) != sets[key][part]:
                raise ValueError(path)
            z.write(path, part + '.img')
    with zipfile.ZipFile(tmp) as z:
        for p in sizes:
            with z.open(p + '.img') as f:
                if hashlib.file_digest(f, 'sha256').hexdigest() != sets[key][p]:
                    raise ValueError(p)
        if z.read(binary).decode() != script(key):
            raise ValueError(binary)
    tmp.replace(package)
    print(sha(package), ' ' + package.name, flush=True)


if __name__ == '__main__':
    for name in sys.argv[3:] or sets:
        build(Path(sys.argv[1]), Path(sys.argv[2]), name)
