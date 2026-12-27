"""Check the three A23 vendor GKI modules against the kernel that will load them."""
from pathlib import Path
import re
import struct
import subprocess
import sys
import tempfile


def require(ok, reason):
    if not ok:
        raise SystemExit(reason)


def check(out, folder):
    cert = folder / "module-cert.pem"
    der = subprocess.check_output(["openssl", "x509", "-in", cert, "-outform", "DER"])
    image = (out / "arch/arm64/boot/Image").read_bytes()
    require(der in image, "Module signer missing from the kernel Image")
    protected = (out / "include/generated/gki_module_protected_exports.h").read_text()
    exports = set(re.findall(r'"(\w+)"', protected))
    require(exports, "No protected exports")
    release = (out / "include/config/kernel.release").read_text().strip()
    require(release == "6.1.145-android14-0-a23xq", "Unexpected kernel release")
    marker = b"~Module signature appended~\n"
    with tempfile.TemporaryDirectory() as tmp:
        content = Path(tmp) / "unsigned.ko"
        signature = Path(tmp) / "signature.der"
        for name, count in {"libarc4": 2, "rfkill": 15, "tipc": 4}.items():
            module = folder / (name + ".ko")
            data = module.read_bytes()
            require(data.endswith(marker), f"{name}: unsigned module")
            end = len(data) - len(marker) - 12
            header = data[end:end + 12]
            require(header[:8] == bytes.fromhex("0000020000000000"), f"{name}: bad PKCS#7 header")
            length, = struct.unpack(">I", header[8:])
            require(0 < length < end, f"{name}: bad signature length")
            content.write_bytes(data[:end - length])
            signature.write_bytes(data[end - length:end])
            # Pin the only accepted signer to the certificate compiled into Image.
            subprocess.run([
                "openssl", "cms", "-verify", "-binary", "-inform", "DER",
                "-in", signature, "-content", content, "-nointern", "-certfile", cert,
                "-CAfile", cert, "-purpose", "any", "-out", "/dev/null",
            ], check=True)
            require(b"vermagic=" + release.encode() + b" " in content.read_bytes(),
                    f"{name}: incompatible vermagic")
            symbols = subprocess.check_output(["llvm-nm", "--defined-only", content], text=True)
            covered = exports.intersection(re.findall(r" __ksymtab_(\w+)$", symbols, re.M))
            require(len(covered) == count, f"{name}: unexpected protected exports")
            print(f"{name}: verified signature and {len(covered)} protected exports")


if __name__ == "__main__":
    check(Path(sys.argv[1]), Path(sys.argv[2]))
