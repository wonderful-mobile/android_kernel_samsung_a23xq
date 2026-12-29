"""Run the actual private beta, experimental and restore ZIPs on temporary files."""
from pathlib import Path
import shutil
import sys
import tempfile
import zipfile

import build
from test_smart import execute, parts
from trial import image_sha


def verify(folder, lab, root):
    beta, = folder.glob('*5.4-Beta-Smart*.zip')
    experiment, = folder.glob('*6.1-Experimental-Smart*.zip')
    previous, = folder.glob('*Previous-Droidspaces.zip')
    build.smart['boot'] = build.ds61_boot
    build.extra['Image'] = ('image', image_sha)
    for package in [beta, experiment, previous]:
        with zipfile.ZipFile(package) as archive:
            assert archive.testzip() is None
            assert len(archive.namelist()) == len(set(archive.namelist()))
    with tempfile.TemporaryDirectory() as tmp:
        d = Path(tmp)
        (d / 'data').mkdir()

        def check(expected):
            for part in parts:
                assert build.sha(d / part) == expected[part], part

        def install(mode, package, expected):
            assert execute(d, mode, package=package) == parts
            check(expected)
            if mode != 'previous':
                assert execute(d, mode, package=package) == []
                check(expected)

        for part in parts:
            source = lab / ('ds61' if part == 'boot' else 'live/restore61')
            shutil.copyfile(source / (part + '.img'), d / part)
        check(build.smart)
        install('beta54', beta, build.beta54)
        install('smart', experiment, build.smart)
        install('previous', previous, build.beta54)
        install('previous', previous, build.smart)
        print('6.1 to beta to experimental and both history entries restored', flush=True)
        assert execute(d, 'previous', False, package=previous) == []
        assert execute(d, 'beta54', False, 'dtbo', beta)
        check(build.smart)
        assert execute(d, 'previous', False, package=previous) == []
        print('Simulated DTBO failure rolled back all four images', flush=True)
        shutil.copyfile(lab / 'live/restore61/boot.img', d / 'boot')
        install('beta54', beta, build.beta54)
        install('previous', previous, dict(build.smart, boot=build.original_boot))
        print('Original 6.1 install and restore passed', flush=True)
        for part in parts:
            source = root / ('mock54' if part == 'boot' else 'local54')
            shutil.copyfile(source / (part + '.img'), d / part)
        check(build.sets['restore'])
        install('beta54', beta, build.beta54)
        install('previous', previous, build.sets['restore'])
        print('Paired 5.4 install and restore passed', flush=True)
        shutil.copyfile(lab / 'a23-offline/boot.img', d / 'boot')
        assert execute(d, 'beta54', False, package=beta) == []
        assert execute(d, 'smart', False, package=experiment) == []
        print('Both installers rejected the mixed 5.4 image set before writes')


if __name__ == '__main__':
    if not __debug__:
        raise SystemExit('Run with assertions enabled')
    verify(*(Path(arg).resolve() for arg in sys.argv[1:]))
