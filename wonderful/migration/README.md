# A23 5G all-in-one recovery packages

Private SM-A236E development build for A236EXXSHEZI1 and the pinned TWRP
3.7.1_12-0 image only. The installer requires the exact four 5.4 hashes
in images.json. These packages are unsuitable for stock phones, other
firmware, other models or in-place upgrades from another 6.1 build.

## Installation

1. Keep a separate off-device backup and a copy of the Restore-5.4 ZIP.
   Check the download against SHA256SUMS. Have at least 50% charge.
2. Start TWRP. Leave Vendor unmounted. Mount Data with /data/adb available
   or mount a writable /external_sd or /usb_otg volume. Leave at least
   1.5 GiB free for each operation, in addition to space for ZIP files.
3. Select **Install** and choose one **6.1-Experimental** ZIP. This replaces
   boot including the existing ramdisk, vendor, vendor_boot and DTBO.
   The suffix selects KernelSU Next (ksun), BakaSU (bakasu), SukiSU
   (sukisu) or Vanilla (none). Changing root can remove root access.
   No separate base image, kernel ZIP or data wipe is required.
4. Wait for the final verification message. Record the backup location
   shown by the installer. Reboot to System only after success.

## Failure and recovery

Each run saves and verifies all four partitions and SHA256SUMS under a
unique Wonderful-A23.* directory. This is a partition backup only. It does
not copy user data. An ordinary write or readback failure triggers an
attempt to restore the saved bytes before exiting. If verification fails,
stay in recovery. A loss of power, forced restart or kernel crash can
prevent rollback. No boot watchdog or automatic bootloop recovery is provided.

If 6.1 fails to boot, enter TWRP, collect pstore and recovery logs and use
**Install → Restore-5.4**. This ZIP also saves the current four partitions
and needs another 1.5 GiB free. It writes the fixed known-good 5.4.254
KernelSU Next SUSFS 0.9.5 NoMount set embedded in the ZIP. It does not
select a user backup. The restore path deliberately accepts damaged starting
images on the pinned firmware. Only use it for this paired test stack.
Never reflash repeatedly following a storage or backup failure.

## Building locally

Run `python3 test.py` and `python3 build.py INPUT OUTPUT` in this directory.
Create OUTPUT first. INPUT holds local54, local61, mock54/boot.img and
migration-work/mock{ksun,bakasu,sukisu,none}/boot.img. Redirect the build
output to SHA256SUMS in OUTPUT. The builder verifies the pinned sizes
and SHA-256 values before packaging and rereads the compressed images.
Keep all device images and backups private.
