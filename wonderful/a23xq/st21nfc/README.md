# SM-A236E ST21NFC on 6.1.145

This is the external Samsung ST21NFC driver for boards with a high
detection GPIO. Keep sec_nfc for boards with a different controller.
This directory does not change the installer, module list or SMMU.

Build from the repository root after a complete kernel build, with the
same LLVM toolchain and the output directory that produced the target
Image. Use a private temporary directory so no build products are tracked.

```bash
set -eu
out=$PWD/out/kernel
test "$(cat "$out/include/config/kernel.release")" = 6.1.145-android14-0-a23xq
test -s "$out/Module.symvers"
work=$(mktemp -d)
cp wonderful/a23xq/st21nfc/{Makefile,st21nfc.c,st21nfc.h} "$work/"
make -C kernel O="$out" M="$work" ARCH=arm64 LLVM=1 LLVM_IAS=1 HOSTCC=gcc HOSTCXX=g++ LOCALVERSION= modules
llvm-strip --strip-debug "$work/st21nfc.ko" -o "$work/st21nfc-stripped.ko"
"$out/scripts/sign-file" sha256 "$out/certs/signing_key.pem" \
    "$out/certs/signing_key.x509" "$work/st21nfc-stripped.ko"
modinfo "$work/st21nfc-stripped.ko" | grep -E '^(signer|vermagic|alias):'
```

The 27 December 2026 temporary load against the matched 6.1.145
KernelSU-Next build bound I2C 34-0008. The device node appeared after
Samsung init had already run. Applying the vendor policy (nfc:nfc, 0660)
and restarting the ST HAL brought Android NFC to the on state. A physical
tag was not tested. An early boot trial that also replaced the SMMU
module failed with a secure firmware fault. Automatic loading and
permissions remain unverified. Keep the driver out of release images
until a separate boot test and a physical read succeed.
