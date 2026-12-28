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
