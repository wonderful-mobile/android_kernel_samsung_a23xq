"""Build the pinned private A23 namespace trial and rehearse its real payloads."""
import shutil
import sys
import tempfile
from pathlib import Path

import build
import test_smart

# Pin both payloads as a pair. Keep the established smart ZIP unchanged.
boot_sha = 'fd3f1eb098de39dc5f917c94d6f580eecb7ee033581259f60d42c401eb0eb9de'
image_sha = 'fb06764e27eabb101a741441da08a6f8cbed3c83a3be7236fcc2990714ecf260'


def main(root, lab, output):
    assert __debug__
    trial = lab / 'ds61'
    assert build.sha(trial / 'boot.img') == boot_sha
    assert build.sha(trial / 'Image') == image_sha
    build.smart['boot'] = boot_sha
    build.extra['Image'] = ('image', image_sha)
    output.mkdir(parents=True, exist_ok=True)
    for mode in ('smart', 'previous'):
        build.build(root, output, mode, trial=trial)
    install, = output.glob('*Smart*Droidspaces.zip')
    previous, = output.glob('*Previous-Droidspaces.zip')
    with tempfile.TemporaryDirectory() as tmp:
        d = Path(tmp)
        (d / 'data').mkdir()
        for origin in ('source61', 'standard54', 'namespace54'):
            for part in build.sizes:
                if origin == 'source61':
                    path = lab / 'live/restore61'
                elif origin == 'namespace54' and part in build.ds54:
                    path = lab / 'a23-offline'
                else:
                    path = root / ('mock54' if part == 'boot' else 'local54')
                shutil.copyfile(path / (part + '.img'), d / part)
            initial = {p: build.sha(d / p) for p in build.sizes}
            expected = ['boot'] if origin == 'source61' else list(build.sizes)
            assert test_smart.execute(d, 'smart', package=install) == expected
            assert all(build.sha(d / p) == h for p, h in build.smart.items())
            assert test_smart.execute(d, 'smart', package=install) == []
            assert test_smart.execute(d, 'previous', package=previous) == expected
            assert all(build.sha(d / p) == h for p, h in initial.items())
            print(origin, 'install, repeat install and restore passed', flush=True)
        shutil.copyfile(root / 'mock54/boot.img', d / 'boot')
        assert test_smart.execute(d, 'smart', False, package=install) == []
        print('Mixed 5.4 rejected before writes', flush=True)


if __name__ == '__main__':
    if not __debug__:
        raise SystemExit('Run without -O')
    main(*(Path(p).resolve() for p in sys.argv[1:]))
