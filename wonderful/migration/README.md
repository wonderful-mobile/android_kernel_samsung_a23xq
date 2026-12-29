# A23 5G all-in-one recovery packages

Private SM-A236E development build for A236EXXSHEZI1 and the pinned TWRP
3.7.1_12-0 image only. Keep all packages local. The experimental 6.1 branch has a
history of resets. Keep an off-device recovery copy before testing.

## Smart 6.1 and Restore Previous

Use the matching **Smart-KSUN-SUSFS-NoMount** and **Restore-Previous** ZIPs.
The kernel is 6.1.145 build c95210079264, KernelSU Next 3.4.2, SUSFS
2.4.0 and NoMount 24. The Droidspaces packages below also use smart backup history.

1. Check SHA256SUMS. Charge to at least 50% as measured by TWRP. Leave
   Vendor unmounted. Mount decrypted Data with writable /data/adb for
   the private history index. Keep the ZIPs accessible in recovery.
2. Allow 1.5 GiB per migration or 160 MiB per boot update, plus the same
   space for the backup made during restore. Images go to /data/adb first,
   then mounted /external_sd or /usb_otg if needed. Protect removable
   storage and keep the same volume available for restore.
3. Select **Install → Smart**. Detection runs automatically before writing.
   Record the displayed Wonderful-A23.* backup path. Wait for verification
   before rebooting.

| Starting state | Action |
| --- | --- |
| Exact four paired 5.4 images in images.json | Save and replace vendor, DTBO, vendor_boot and boot, including ramdisk |
| Supported 6.1.145 A23 boot with matched vendor_boot and DTBO | Verify vendor, preserve ramdisk and replace only the kernel in boot |
| Repacked boot already identical | Exit without changing backup history |
| Unrecognized or incompatible setup | Abort before partition writes |

A modified F2FS vendor must mount read-only without journal recovery and
match the pinned rfkill, libarc4, tipc and msm_kgsl module hashes. Other
vendor changes are preserved. These checks cannot establish compatibility
of every third-party change. The boot repacker checks the A23 kernel banner,
replacement kernel, ramdisk, header and image size. An unrelated kernel,
custom disk layout or another firmware may fail the checks.

### Undo a smart installation

In the same TWRP, mount decrypted Data and any original backup media, leave
Vendor unmounted and select **Install → Restore Previous**. This restores
the most recent smart backup for this device. A 6.1 update returns to the
previous boot image. A full migration returns to all four original images.
Each successful restore removes one history entry and keeps the backup
files. It saves the displaced images separately. A missing or changed
receipt, damaged backup or different current partition hashes block restore.
The backup index lives under /data/adb/.wonderful-a23-DEVICE_SERIAL. Wiping
Data removes it. Earlier backups without a smart receipt remain manual.
Power loss may require manual recovery. The ZIPs do not back up personal data.

## Original fixed packages

The original 6.1 packages require the exact four 5.4 hashes in images.json.
The fixed Restore-5.4 package always writes the bundled 5.4 set.

### Installation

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

### Failure and recovery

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

For the smart pair, INPUT is the local complete directory with its
sibling sus61 containing mocksus/boot.img and the pinned paired ZIP.
Run these checks from this directory with qemu-arm on PATH. The integration
test uses temporary regular files and mocks device and mount checks.

```sh
python3 test.py
python3 build.py INPUT OUTPUT smart previous > OUTPUT/SHA256SUMS
python3 test_smart.py OUTPUT
```

## Private 0.9.5 Droidspaces trial

These are separate local engineering packages for the tested SM-A236E,
A236EXXSHEZI1 and TWRP 3.7.1_12-0. Keep the Smart and Restore Previous
Droidspaces ZIPs together. Leave vendor unmounted and mount decrypted
Data. The installer requires at least 50% battery. Check SHA256SUMS.
Do not publish phone vendor images or backup receipts.

On the known 6.1 stack the installer preserves the boot ramdisk and
updates only boot. Smart checks modified vendor modules before accepting
a compatible 6.1 update. A complete known 5.4 set, either the original
paired build or the tested POSIX namespace pair, requires all four
partitions. Mixed 5.4 sets are rejected. Retain the private backup
directory and history index for Restore Previous.

Build in a dedicated checkout using the public certificate matching the
installed modules. The trial never rebuilds KGSL or changes GPU clocks.

```sh
A23_VENDOR_CERT=/path/to/module-cert.pem bash wonderful/build.sh --root ksun --droidspaces
python3 wonderful/migration/test_smart.py
python3 wonderful/migration/trial.py /path/to/complete /path/to/wonderful-lab-095 /path/to/private-output
```

The first command builds a kernel for validation only. The last command
requires the pinned, independently verified Image and boot.img under
the lab's ds61 directory, the existing private migration inputs and
both reference 5.4 image sets. It checks hashes before packaging and
rehearses recovery using temporary files. A new build requires a fresh
ABI, certificate, image and restore audit before updating the pins.

The Android release remains 6.1.145-android14-0-a23xq. Wonderful 0.9.5
appears in the build version. The trial uses POSIX message queues to
enable IPC namespaces while keeping System V IPC and IPv6 NAT off.

### 5.4 Beta and 6.1 Experimental round trip

The private 5.4 Beta Smart installer accepts the exact earlier paired
5.4 set or either pinned 6.1 set. It verifies and backs up all four
partitions before replacing them, including the boot ramdisk. An exact
match with the target leaves the phone and backup history unchanged.
Modified 6.1 images, including custom ramdisks, cannot use this downgrade
path. Restore Previous uses the most recent successful transaction, so a
boot-only 6.1 update can restore another 6.1 build.

Build the 6.1 Droidspaces pair above first. Use a private staging directory
containing the verified 5.4 Droidspaces `boot.img` and `vendor.img`, plus
the paired 5.4 `vendor_boot.img` and `dtbo.img`. In the repository root run

```sh
python3 wonderful/migration/build.py /path/to/stage54 /path/to/private-output beta54
python3 wonderful/migration/test_beta54.py /path/to/private-output /path/to/wonderful-lab-095 /path/to/complete
```

The test uses the same reference directories as `trial.py`. It compares
the packaged scripts to the sources, exercises both directions, restores
two history entries, simulates a DTBO write failure and rejects mixed
images. These ZIP tests use temporary files and simulated recovery I/O.
The tested 5.4 images booted on hardware through a separate installation.
Only the 6.1 boot-only path of this ZIP set has run on the handset.
