"""Assemble private SM-A236E recovery packages from verified raw images."""
import hashlib
import json
import sys
import zipfile
from pathlib import Path

here = Path(__file__).resolve().parent
ds54 = {
    'vendor': 'd48fbc4159a93096d4955c2b5026dd0874f47804e9d38a3f612df217a2fce868',
    'boot': 'e8d2b05ba864d9ff8e85af6ccea17089162d202aaf269ed9372ffc4996ec7a23',
}
sets = json.loads((here / 'images.json').read_text())
sizes = dict(vendor=1112350720, dtbo=8388608, vendor_boot=100663296, boot=100663296)
ds61_boot = 'fd3f1eb098de39dc5f917c94d6f580eecb7ee033581259f60d42c401eb0eb9de'
original_boot = '8bc9c125101b1b2e4665b55ff655969c8d7b94f5568abe81450fe715a3397e8f'
smart = dict(sets['ksun'], boot=original_boot)
extra = {
    'Image': ('image', '7e68f5b86055bc00b1d6d9c679c295077a213cc9c025c08f533ce7001b7f4695'),
    'magiskboot': ('tool', '9c07b15a7a0cfee8413b4f1f068227938d30cffb6774dac7b8eba0013c58df70'),
    'modules.sha256': ('manifest', 'ce3b6c76566739036ab05c86e56bce9dccf4e038daf415c2eeff9bee49579e6d'),
}
beta54 = dict(sets['restore'], **ds54)
special = {'beta54': '5.4-Beta-Smart-KSUN-SUSFS-NoMount-Droidspaces',
           'smart': '6.1-Experimental-Smart-KSUN-SUSFS-NoMount', 'previous': 'Restore-Previous'}
binary = 'META-INF/com/google/android/update-binary'


def sha(path):
    with path.open('rb') as f:
        return hashlib.file_digest(f, 'sha256').hexdigest()


def target_set(key):
    if key == 'beta54':
        return beta54
    return smart if key in special else sets[key]


def script(key):
    values = ['mode=' + ('smart' if key == 'beta54' else key)]
    target = target_set(key)
    helpers = ''
    if key in special:
        if key == 'beta54':
            values.extend(f'{p}_61={digest}' for p, digest in sets['ksun'].items() if p != 'boot')
            values.extend(['boot_61=' + original_boot, 'boot_ds61=' + ds61_boot])
            prepare = 'prepare54.sh'
        else:
            values.extend(f'ds54_{p}={digest}' for p, digest in ds54.items())
            values.extend(f'{var}_sha={digest}' for var, digest in extra.values())
            prepare = 'prepare61.sh'
        helpers = (here / 'smart.sh').read_text().replace('# PREPARE\n', (here / prepare).read_text())
    for p, size in sizes.items():
        values += [f'{p}_size={size}', f'{p}_old={sets["restore"][p]}',
                   f'{p}_new={target[p]}']
    return (here / 'install.sh').read_text().replace('# SMART', helpers).replace('# CONFIG', '\n'.join(values))


def build(root, dst, key, *, trial=None):
    restore = key == 'restore'
    name = 'Restore-5.4' if restore else '6.1-Experimental-' + key
    name = special.get(key, name)
    target = target_set(key)
    if trial is not None:
        if key not in ('smart', 'previous'):
            raise ValueError("Only smart and previous modes support a trial")
        name += '-Droidspaces'
    package = dst / f'Wonderful-A23-0.9.5-{name}.zip'
    source = root / ('local54' if restore else 'local61')
    paths = {p: source / (p + '.img') for p in sizes}
    if key == 'beta54':
        # Use the exact verified four-image set from a separate staging directory.
        paths = {p: root / (p + '.img') for p in sizes}
    elif restore:
        paths['boot'] = root / 'mock54/boot.img'
    else:
        paths['boot'] = root / 'migration-work' / ('mock' + key) / 'boot.img'
        paths['vendor'] = source / key / 'vendor.img'
    if key == 'previous':
        paths = {}
    if key == 'smart':
        work = root.parent / 'sus61'
        paths['boot'] = work / 'mocksus/boot.img' if trial is None else trial / 'boot.img'
        paths['vendor'] = source / 'ksun/vendor.img'
        paired, = work.glob('*SUSFS-c95210079264-NoMount-paired.zip')
    tmp = package.with_suffix('.partial')
    with zipfile.ZipFile(tmp, 'w', zipfile.ZIP_DEFLATED, compresslevel=1) as z:
        z.writestr(binary, script(key))
        z.writestr(binary.replace('update-binary', 'updater-script'), '# Shell installer\n')
        if key == 'smart':
            with zipfile.ZipFile(paired) as original:
                for item, (_, digest) in extra.items():
                    src = 'tools/magiskboot' if item == 'magiskboot' else item
                    if trial is not None and item == 'Image':
                        data = (trial / 'Image').read_bytes()
                    else:
                        data = original.read(src)
                    if hashlib.sha256(data).hexdigest() != digest:
                        raise ValueError(item)
                    z.writestr(item, data)
        for part, path in paths.items():
            if path.stat().st_size != sizes[part] or sha(path) != target[part]:
                raise ValueError(path)
            z.write(path, part + '.img')
    with zipfile.ZipFile(tmp) as z:
        if key == 'smart':
            for item, (_, digest) in extra.items():
                if hashlib.sha256(z.read(item)).hexdigest() != digest:
                    raise ValueError(item)
        for p in paths:
            with z.open(p + '.img') as f:
                if hashlib.file_digest(f, 'sha256').hexdigest() != target[p]:
                    raise ValueError(p)
        if z.read(binary).decode() != script(key):
            raise ValueError(binary)
    tmp.replace(package)
    print(sha(package), ' ' + package.name, flush=True)


if __name__ == '__main__':
    for name in sys.argv[3:] or sets:
        build(Path(sys.argv[1]), Path(sys.argv[2]), name)
