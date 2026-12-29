"""Run actual transaction logic on regular files with simulated recovery I/O."""
import hashlib
import subprocess
import tempfile
import zipfile
from pathlib import Path
import build

parts = list(build.sizes)
old = {p: ('before-' + p).encode() for p in parts}
new = {p: ('after--' + p).encode() for p in parts}


def run(case):
    with tempfile.TemporaryDirectory() as root:
        d = Path(root)
        script = build.script('ksun')
        for p, size in build.sizes.items():
            script = script.replace(f"{p}_size={size}", f"{p}_size={len(new[p])}")
        for p in parts:
            (d / p).write_bytes(old[p])
            for k, data in [('restore', old), ('ksun', new)]:
                script = script.replace(build.sets[k][p], hashlib.sha256(data[p]).hexdigest())
        if case == 'unknown':
            (d / 'boot').write_bytes(b'unknown')
        initial = {p: (d / p).read_bytes() for p in parts}
        with zipfile.ZipFile(d / 'test.zip', 'w') as z:
            for p in parts:
                z.writestr(p + '.img', b'bad' if case == 'damaged' and p == 'boot' else new[p])
        fake = """
node() { echo "$PWD/$1"; }
preflight() { :; }
storage() { save=$PWD/save; mkdir "$save"; }
sync() { :; }
blockdev() { :; }
dd() {
    command dd "$@" || return 1
    if [ "$2" = "of=$PWD/$case" ] && [ ! -e failed ]; then
        touch failed
        echo truncated >"$case"
        return 1
    fi
}
"""
        if case == 'no-space':
            fake += 'storage() { fail "no space"; }\n'
        if case == 'backup':
            fake += 'sync() { echo broken >save/boot.img; }\n'
        script = script.replace('/tmp/wonderful-a23', '$PWD/tmp').replace('2100000', '0')
        pos = script.index('ui "Wonderful A23')
        script = script[:pos] + fake + 'case=' + case + '\n' + script[pos:]
        (d / 'run').write_text(script)
        proc = subprocess.run(['sh', 'run', '3', '1', 'test.zip'], cwd=d, capture_output=True)
        assert (proc.returncode == 0) == (case == 'success'), (proc.stdout, proc.stderr)
        if case in parts:
            assert b'Rollback verified' in proc.stdout, proc.stdout
        if case == 'success' or case in parts:
            assert all((d / 'save' / (p + '.img')).read_bytes() == old[p] for p in parts)
        assert {p: (d / p).read_bytes() for p in parts} == (new if case == 'success' else initial)
        print(case, 'passed')


for scenario in ['success', 'unknown', 'damaged', 'backup', 'no-space'] + parts:
    run(scenario)
