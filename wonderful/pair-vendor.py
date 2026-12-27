"""Make a new A23 vendor image for the verified, read-only 6.1.145 F2FS layout.

This port uses 4 KiB blocks, direct contiguous data, no compression, no inode
checksums and no per-file verity for these three module files. Refuse any other
input. Do not resize extents, change the block map or touch filesystem flags.
"""
import hashlib
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile

BASE = "4b6f6da00a18fd4f06d144f11e24371f77694212a75d57619b372271ab8a5b84"
BLOCK = 4096
# Inode block and SHA-256 of the old file in the exact base image above.
MODULES = {
    "libarc4.ko": (269327, "c58f110952d4775b733da53875c22384f8c901f88846e17b6fce0e145a14becc"),
    "rfkill.ko": (269198, "dfe4ca51dde1cf62b0fb0467b56643dd87939cac4da75252258082ee003bb532"),
    "tipc.ko": (269149, "3aa0c2391bf1c7d3c3b9a990da3abb080a637ec986df93598496120f9dbcf252"),
}


def require(ok, reason):
    if not ok:
        raise SystemExit(reason)


def replace(image, name, data):
    inode, old_digest = MODULES[name]
    image.seek(inode * BLOCK)
    node = image.read(BLOCK)
    # See struct f2fs_inode in include/linux/f2fs_fs.h.
    links, size, blocks = struct.unpack_from("<IQQ", node, 12)
    length, = struct.unpack_from("<I", node, 88)
    require(links == 1 and node[92:92 + length] == name.encode(), f"{name}: wrong inode")
    count = (size + BLOCK - 1) // BLOCK
    require(count + 1 == blocks and (len(data) + BLOCK - 1) // BLOCK == count,
            f"{name}: module no longer fits the original extent")
    addresses = struct.unpack_from(f"<{count}I", node, 360)
    first = addresses[0]
    require(addresses == tuple(range(first, first + count)), f"{name}: fragmented")
    image.seek(first * BLOCK)
    original = image.read(count * BLOCK)
    require(hashlib.sha256(original[:size]).hexdigest() == old_digest,
            f"{name}: old module does not match")
    require(not any(original[size:]), f"{name}: unexpected trailing data")
    image.seek(first * BLOCK)
    image.write(data.ljust(count * BLOCK, b"\0"))
    image.seek(inode * BLOCK + 16)
    image.write(struct.pack("<Q", len(data)))


def main(src, out, pair, dest):
    require(src.is_file() and not dest.exists(), "Need a regular base image and a new output path")
    subprocess.run([sys.executable, Path(__file__).with_name("verify-gki.py"), out, pair], check=True)
    with tempfile.TemporaryDirectory(dir=dest.parent) as tmp:
        staged = Path(tmp) / "vendor.img"
        shutil.copyfile(src, staged)
        with staged.open("r+b") as image:
            require(hashlib.file_digest(image, "sha256").hexdigest() == BASE,
                    "Unsupported vendor image. Use a copy of the original port.")
            for name in MODULES:
                replace(image, name, (pair / name).read_bytes())
        # Link only after all checks pass. Never overwrite an earlier working copy.
        os.link(staged, dest)


if __name__ == "__main__":
    if len(sys.argv) != 5:
        raise SystemExit("usage: pair-vendor.py BASE_VENDOR_IMG OUT_KERNEL MODULE_DIR NEW_VENDOR_IMG")
    main(*map(Path, sys.argv[1:]))
