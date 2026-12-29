# A23 5G GPU bin audit

With an A23 attached, run the following from the kernel tree after building
`dtc`. Put the Android LLVM toolchain on PATH or pass `--clang`. Set
`ANDROID_SERIAL` when multiple devices are present.

```sh
tools/a23xq/gpu-bin.py --dtc out/scripts/dtc/dtc /path/to/vendor_boot.img
```

This reads the KGSL speed-bin property, removes its temporary executable,
and compares the exposed maximum with the selected device-tree table.
Use `--bin 177` for an offline comparison without accessing a phone.
Both the A23 5.4 and 6.1 vendor images select 840 MHz at RPMh level 0x180 for
bin 177. The 900 MHz entries use level 0x1a0 on other bins. A DT node suffix
is an index, not a speed-bin ID. RPMh levels are corner identifiers, not mV.
No clock, regulator, firmware or thermal settings are written.

## Android 14 compatibility preflight

On the SM-A236E the framework compatibility matrix at level 5 requires
IP6_NF_NAT disabled and MODVERSIONS enabled. The 0.9.5 e5615400a6bf
packages boot on the test stack with a system compatibility warning.
Simply switching both options broke the module version check against all
50 top-level vendor modules in the 0d40b2d330f5 test build. Do not flash
that experiment.

Run the offline check with a copy of the phone's
`/system/etc/vintf/compatibility_matrix.5.xml` and the corresponding
`/vendor/lib/modules` directory. Use the completed build's Module.symvers.

```sh
python3 tools/a23xq/check-compat.py out/.config compatibility_matrix.5.xml \
    --symvers out/Module.symvers --modules vendor/lib/modules
```

Omit both optional paths for a config-only check. The tool matches
5.4.254 conditional requirements and the top-level .ko symbol versions.
Nested alternative module sets must be checked separately. An unresolved
symbol can come from a separate provider. Passing this screen alone does
not establish binary compatibility or replace a real boot test.

## Private SM-A236E paired builds

The 0.9.5 NoMount kernel uses MODVERSIONS to satisfy the Android matrix.
The original vendor modules fail module_layout checks with this build.
The ordinary AnyKernel3 ZIP replaces the kernel only. Its preflight requires the exact matching
vendor, vendor_boot and DTBO. Never mix these with the 6.1 images.

Build the kernel and its modules first. In the same build shell, run
`tools/a23xq/paired-modules.sh /path/to/external /path/to/out` with a clean
checkout of [the A23 sources](https://github.com/edward0181/android_kernel_samsung_a23xq/tree/df3761391be33b7faed23a7b80522c3a9cdf4abe).
This produces the four RMNET modules, HDM and WLAN. The remaining 44
loaded modules come from the kernel build. The WLAN firmware expects
the configuration directly under wlan/qca_cld.

The helper does not create a vendor filesystem. For each private image,
verify the extracted files, module dependencies and all symbol versions
against each target kernel. Changing the vendor payload requires a new
digest in wonderful/paired-check.sh and fresh hardware validation.

## Wonderful 0.9.5 Beta with Droidspaces

The SM-A236E test build uses KernelSU Next, SUSFS and NoMount 24.
It retains the stock GPU table. The tested bin 177 tops out at 840 MHz.
The Droidspaces configuration changes module versions, so keep the
output and its vendor modules together.

```sh
DROIDSPACES=1 ./build.sh --root ksun --susfs --no-zip
tools/a23xq/paired-modules.sh /path/to/external out-droidspaces
```

Use the same toolchain environment for both commands. Check the resulting
vendor directory against `out-droidspaces/.config` and
`out-droidspaces/Module.symvers` as described above. All 50 modules
passed on the tested pair. The phone booted Android and ran a minimal
container with its own PID 1. Full distribution startup and container
networking remain untested.

Use the [recovery package tools on the 6.1 branch](https://github.com/wonderful-mobile/android_kernel_samsung_a23xq/tree/wonderful-6.1-experiment/wonderful/migration)
for the private four-partition Beta installer and Restore Previous. The
installer pins the tested image hashes. A new kernel build needs its own
compatibility and hardware checks before packaging. Keep images local.
