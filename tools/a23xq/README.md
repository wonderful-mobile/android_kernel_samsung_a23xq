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
