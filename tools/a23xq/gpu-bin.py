#!/usr/bin/env python3
"""Read KGSL's actual speed bin and match that ID against a Blair vendor boot DTB."""
import argparse
from pathlib import Path
import re
import struct
import subprocess
import tempfile


def gpu_levels(dts):
    bins = {}
    # A node suffix is an ordinal. Only qcom,speed-bin identifies a chip bin.
    for block in re.split(r'qcom,gpu-pwrlevels-[^\s{]+\s*\{', dts)[1:]:
        block = block.split('};', 1)[0]
        values = []
        for key in ('speed-bin', 'gpu-freq', 'level'):
            value = re.search(r'qcom,' + key + r'\s*=\s*<(0x[0-9a-fA-F]+|[0-9]+)>;', block)
            if not value:
                raise ValueError('Incomplete GPU power level')
            values.append(int(value[1], 0))
        speed, freq, corner = values
        if speed in bins or not re.search(r'\breg = <(?:0x0+|0)>;', block):
            raise ValueError('Duplicate speed bin or first entry is not level zero')
        bins[speed] = freq, corner
    if not bins:
        raise ValueError('No GPU power levels')
    return bins


def read_dtb(path, dtc):
    with path.open('rb') as stream:
        header = stream.read(4096)
        version, page = struct.unpack_from('<II', header, 8)
        if header[:8] != b'VNDRBOOT' or version != 3 or page != 4096:
            raise ValueError('Expected a Blair v3 vendor_boot image')
        size, = struct.unpack_from('<I', header, 24)
        dtb_size, = struct.unpack_from('<I', header, 2100)
        stream.seek(page + (size + page - 1) // page * page)
        dtb = stream.read(dtb_size)
        if len(dtb) != dtb_size:
            raise ValueError('Truncated DTB section')
    boards = []
    while dtb:
        if len(dtb) < 40:
            raise ValueError('Truncated DTB header')
        magic, length = struct.unpack_from('>II', dtb)
        if magic != 0xd00dfeed or not 40 <= length <= len(dtb):
            raise ValueError('Malformed DTB')
        text = subprocess.check_output([dtc, '-q', '-q', '-q', '-I', 'dtb', '-O', 'dts'],
                                       input=dtb[:length]).decode()
        # Stock 5.4 appends a separate RTIC data tree after the board.
        if '"qcom,blair"' in text:
            boards.append(text)
        elif 'qcom,rtic-id' not in text:
            raise ValueError('Unknown device tree in the vendor image')
        dtb = dtb[length:]
    if len(boards) != 1:
        raise ValueError('Expected one Blair board DTB')
    text = boards[0]
    return gpu_levels(text)


def read_device(clang):
    def adb(*args):
        return subprocess.check_output(['adb', *args])
    if adb('shell', 'getprop ro.product.device').strip() != b'a23xq':
        raise ValueError('Set ANDROID_SERIAL to the A23 5G')
    with tempfile.TemporaryDirectory() as temp:
        local = Path(temp) / 'read-bin'
        subprocess.run([clang, '--target=aarch64-linux-android', '-nostdlib', '-static',
                        '-fuse-ld=lld', Path(__file__).with_name('kgsl-speed-bin.S'),
                        '-o', local], check=True)
        remote = adb('shell', 'mktemp /data/local/tmp/wf-bin-XXXXXX').decode().strip()
        if not re.fullmatch(r'/data/local/tmp/wf-bin-[a-zA-Z0-9]{6}', remote):
            raise ValueError('Unexpected temporary path')
        try:
            adb('push', local, remote)
            adb('shell', 'chmod', '755', remote)
            speed, = struct.unpack('<I', adb('shell', '-T', remote))
        finally:
            adb('shell', 'rm', '-f', remote)
    freqs = adb('shell', 'cat /sys/class/kgsl/kgsl-3d0/gpu_available_frequencies')
    return speed, max(map(int, freqs.split()))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('vendor_boot', type=Path)
    parser.add_argument('--dtc', default='dtc')
    parser.add_argument('--clang', default='clang')
    parser.add_argument('--bin', type=int, help='Offline comparison, skips ADB')
    args = parser.parse_args()
    bins = read_dtb(args.vendor_boot, args.dtc)
    speed, maximum = (args.bin, None) if args.bin is not None else read_device(args.clang)
    if speed not in bins:
        raise SystemExit(f'Bin {speed} is absent from this DTB')
    for value, (hz, level) in sorted(bins.items()):
        print(f'{"*" if value == speed else " "} bin {value:3}: {hz // 1000000} MHz, RPMh level 0x{level:x}')
    if maximum is not None and maximum != bins[speed][0]:
        raise SystemExit(f'Live maximum {maximum} Hz differs from the selected DTB')


if __name__ == '__main__':
    main()
