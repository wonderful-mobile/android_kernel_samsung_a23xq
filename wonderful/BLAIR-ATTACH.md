# A23 5G delayed stream match experiment

**Boot experiment on SM-A236E.** Keep this branch separate from release builds.
The Samsung 5.4 driver waits until domain attachment to program a new
stream match. The 6.1 driver issues a FAULT entry at allocation. On the
SM-A236E, firmware reported invalid S2CR values for both 0x20300 and
0x20000. RWC 475 still ended in a fatal SMMU reset. Neither the failing
stream nor the stage that issued those writes is known.

This branch retains the original entry encoding. For Blair v500 slots
using skip-init it checks the actual SMR and controller configuration
while holding the stream map lock. If the slot is empty and unmatched
streams already fault, an eligible initial request leaves the slot empty.
On attachment it programs the requested domain and orders that write
before enabling the match. Handoffs, extended IDs and custom writers
are excluded. Reset and release paths are unchanged.

Run `python3 wonderful/test-blair.py` with a C compiler to exercise the
guard, register write order and repeated attachments using mock registers.
This cannot model firmware, asynchronous DMA or real hardware timing.
The controller may lack the required settings at allocation time, in
which case the driver retains the original write. In particular the
driver registers with the IOMMU core before its own device reset.
Any future supervised hardware test needs a retained trace of the actual
slot, client, controller configuration and reset counter. Look for
`Blair: deferring match` or `Blair: writing fault`. Keep the original NFC configuration for
that comparison and retain the matched 5.4 recovery set.

The first 64 v500 FAULT allocation decisions on Blair log the controller,
client device, slot, stream ID, mask, sCR0, pin and software validity.
The sCR0 sample is taken for logging after the decision. A write message
records intent before the register write. It cannot establish whether
firmware accepted it. Compare retained kernel messages to secure monitor
timestamps for the same reset. The limit applies across controllers
and excludes later attach, release and reset paths.


## Initial hardware observations, 28 December 2026

Two starts with the 7220a2c71 KernelSU-Next pair and the trace module
reached Android. Each logged 44 deferred matches and three FAULT requests
in slots 1, 2 and 3. The clients varied across boots. A third start with
ST21NFC added reached Android with NFC on. The reset history counter
remained at 478. Successful boots do not prove that the earlier firmware
failures have been eliminated. The two early modules are external to the
kernel ZIP.

The diagnostic repacker in `wonderful/a23xq/ramdisk.py` checks the
recorded base vendor_boot and the SHA-256 values of the two previously
verified modules. It accepts the trace driver alone or the trace driver
plus ST21NFC. A local test key is required. Never combine it with the
older FAULT encoding change. The readback branch is a different
experiment and was not used for these boots.

### Combined driver and shutdown test

The same signed early modules were verified against 5905270669e0
and tested with its matching vendor image. One start from recovery
and two warm restarts reached Android with NFC on, both SIMs loaded
and NoMount 24. Both retained restart logs lacked the SM5714 suspended
transfer warning seen on 7220a2c71. Across the six Android starts the
counter stayed at 478. Each start deferred 44 mappings and still logged
FAULT requests in slots 1, 2 and 3. This is a short USB-connected
test on one device. Cold starts, physical NFC reads, longer testing
and identification of the previously rejected firmware requests
remain open. Keep the combination on hold.

## SM-A236E handoff trial, 28 December 2026

Firmware left SDHCI, USB and UFS translated in slots 1–3 (stream IDs
0x40, 0xe0 and 0x60). Fault writes read back as the original translations.
Preserve these entries on the observed controller layout before allocating
other clients. The display handoff and bypass policy remain in effect.

The private 0.9.5 NoMount vendor_boot contains the updated SMMU and ST21NFC
modules. The installer checks its digest before modifying boot. All four
kernel variants passed offline module import checks. KernelSU Next reached
Android after installation, warm restart and unplugged startup with the
reset counter at 479 throughout. The previous fatal NoC event remains
unexplained. These short trials cannot establish long-term reliability.
