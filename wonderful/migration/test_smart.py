"""Exercise both recovery ZIPs with file-backed targets. All hardware I/O is mocked."""
import hashlib
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import zipfile

import build

mocks = r'''
node() { echo "$PWD_DEV/$1"; }
PWD_DEV=$PWD
preflight() { :; }
mounted_base() { return 0; }
storage() { save=$(mktemp -d "$data/Wonderful-A23.XXXXXX"); }
getprop() { echo testphone; }
sync() { :; }
blockdev() { :; }
mount() { mkdir -p "$tmp/vendor/lib"; cp -r "$PWD_DEV/modules" "$tmp/vendor/lib/"; }
umount() { :; }
dd() {
    case "$2" in of=*.hdr) command dd "$@"; return ;; esac
    echo "$2" >>"$PWD_DEV/writes"
    command dd "$@" || return 1
    if [ "$2" = "of=$PWD_DEV/$fault" ] && [ ! -e failed ]; then
        touch failed
        echo broken >"$fault"
        return 1
    fi
}
'''
parts = list(build.sizes)
small = {p: (p + '-old').encode() for p in parts}
large = {p: (p + '-new').encode() for p in parts}


def sha(data):
    return hashlib.sha256(data).hexdigest()


def execute(d, mode, ok=True, fault='', package=None):
    script = build.script(mode)
    if package:
        with zipfile.ZipFile(package) as z:
            assert z.read(build.binary).decode() == script
        script = script.replace('"$tmp/magiskboot" unpack', 'qemu-arm "$tmp/magiskboot" unpack')
        script = script.replace('"$tmp/magiskboot" repack', 'qemu-arm "$tmp/magiskboot" repack')
    else:
        package = d / 'test.zip'
        for p, size in build.sizes.items():
            script = script.replace(f'{p}_size={size}', f'{p}_size={len(small[p])}')
            script = script.replace(build.sets['restore'][p], sha(small[p]))
            script = script.replace(build.smart[p], sha(large[p]))
        with zipfile.ZipFile(package) as z:
            for item, (_, digest) in build.extra.items():
                script = script.replace(digest, sha(z.read(item)))
        script = script.replace('    repack\n', '    cp "$tmp/Image" "$tmp/boot.img"\n')
    script = script.replace('/tmp/wonderful-a23', str(d / 'tmp')).replace('/data/adb', str(d / 'data'))
    script = script.replace('2100000', '0')
    pos = script.index('ui "Wonderful A23')
    (d / 'run').write_text(script[:pos] + mocks + script[pos:])
    (d / 'writes').write_text('')
    proc = subprocess.run([os.environ.get('TEST_SH', 'sh'), 'run', '3', '1', package],
                          env=dict(os.environ, fault=fault), cwd=d, capture_output=True)
    assert (proc.returncode == 0) == ok, (mode, proc.stdout, proc.stderr)
    return [Path(line).name for line in (d / 'writes').read_text().splitlines()]


def fixtures(d, state):
    (d / 'data').mkdir()
    for part, content in state.items():
        (d / part).write_bytes(content)
    modules = d / 'modules'
    modules.mkdir()
    manifest = ''
    for name in ('rfkill.ko', 'libarc4.ko', 'tipc.ko', 'msm_kgsl.ko'):
        (modules / name).write_bytes(name.encode())
        manifest += sha(name.encode()) + '  ' + name + '\n'
    with zipfile.ZipFile(d / 'test.zip', 'w') as z:
        for p in parts:
            z.writestr(p + '.img', large[p])
        z.writestr('Image', large['boot'])
        z.writestr('magiskboot', b'unused')
        z.writestr('modules.sha256', manifest)


def state(d):
    return {p: (d / p).read_bytes() for p in parts}


def scenario(case):
    with tempfile.TemporaryDirectory() as directory:
        d = Path(directory)
        initial = small if case == 'migration' else dict(large, vendor=b'custom!!', boot=b'userboot')
        fixtures(d, initial)
        assert execute(d, 'previous', False) == []
        if case == 'bad-module':
            (d / 'modules/rfkill.ko').write_bytes(b'wrong')
            assert execute(d, 'smart', False) == [] and state(d) == initial
            return
        if case == 'unknown':
            (d / 'dtbo').write_bytes(b'unknown!')
            assert execute(d, 'smart', False) == []
            return
        if case == 'failed-install':
            assert execute(d, 'smart', False, 'boot') == ['boot', 'boot']
            assert state(d) == initial and execute(d, 'previous', False) == []
            return
        scope = parts if case == 'migration' else ['boot']
        assert execute(d, 'smart') == scope
        installed = dict(initial, **{p: large[p] for p in scope})
        assert state(d) == installed
        assert execute(d, 'smart') == []
        backup, = (d / 'data').glob('Wonderful-A23.*')
        assert {p.stem for p in backup.glob('*.img')} == set(scope)
        if case in ('corrupt', 'receipt', 'changed'):
            file = {'corrupt': backup / 'boot.img', 'receipt': backup / 'transaction', 'changed': d / 'vendor'}[case]
            file.write_bytes(b'damaged!')
            before = state(d)
            assert execute(d, 'previous', False) == [] and state(d) == before
            return
        if case == 'failed-restore':
            assert execute(d, 'previous', False, 'boot') == ['boot', 'boot']
            assert state(d) == installed
        assert execute(d, 'previous') == scope and state(d) == initial
        assert execute(d, 'previous', False) == []


def integration(folder):
    folder = folder.resolve()
    work = folder.parent.parent / 'sus61'
    with tempfile.TemporaryDirectory() as directory:
        d = Path(directory)
        (d / 'data').mkdir()
        inputs = dict(boot=work / 'prior-ui/boot.img', vendor=folder.parent / 'local61/ksun/vendor.img',
                      vendor_boot=folder.parent / 'local61/vendor_boot.img', dtbo=folder.parent / 'local61/dtbo.img')
        import shutil
        for part, file in inputs.items():
            shutil.copyfile(file, d / part)
        install, = folder.glob('*Smart*.zip')
        restore, = folder.glob('*Previous.zip')
        assert execute(d, 'smart', package=install) == ['boot']
        assert build.sha(d / 'boot') == build.smart['boot']
        assert execute(d, 'smart', package=install) == []
        assert execute(d, 'previous', package=restore) == ['boot']
        assert all(build.sha(d / p) == build.sha(file) for p, file in inputs.items())
        print('Real 6.1 boot, QEMU repack, no-op and exact restore passed')
        for part in parts:
            source = 'mock54' if part == 'boot' else 'local54'
            shutil.copyfile(folder.parent / source / (part + '.img'), d / part)
        assert execute(d, 'smart', package=install) == parts
        assert all(build.sha(d / p) == build.smart[p] for p in parts)
        assert execute(d, 'previous', package=restore) == parts
        assert all(build.sha(d / p) == build.sets['restore'][p] for p in parts)
        print('Real 5.4 migration and four-partition restore passed')


if __name__ == '__main__':
    for name in ('migration', 'modified', 'bad-module', 'unknown', 'corrupt', 'receipt',
                 'changed', 'failed-install', 'failed-restore'):
        scenario(name)
        print(name, 'passed')
    if len(sys.argv) > 1:
        integration(Path(sys.argv[1]))
