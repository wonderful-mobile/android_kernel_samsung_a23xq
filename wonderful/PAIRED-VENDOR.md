# A23 5G Linux 6.1.145 development images

Keep these candidates private until the paired vendor filesystem, early boot
and radio functions have passed on the phone. The kernel ZIP cannot migrate
from Linux 5.4 or update a vendor image.

The 6.1.145 port uses a read-only F2FS vendor filesystem. Three protected GKI
providers (rfkill, libarc4 and tipc) are modules. The build compiles them from
the same tree as the kernel, strips debug sections, signs with Kbuild's current
key and verifies against the certificate in Image. It retains the GKI export
and modversion checks. Rebuilding in a new output directory can change the key.
Keep the kernel and its matching module set together. Never distribute the
private key in the output directory.

After a clean build, use the new `.modules` directory next to the ZIP.
Build on a Linux host with the same Android LLVM tools, Python 3 and OpenSSL
on PATH as the kernel build.

```sh
python3 wonderful/pair-vendor.py ORIGINAL_VENDOR_IMG out/kernel MODULE_DIR NEW_VENDOR_IMG
```

The tool accepts only the recorded original port image and writes a new file.
It checks each inode and its original content, requires the new file to occupy
exactly the same blocks, and changes only those blocks and the three size fields.
Validate the resulting filesystem read-only and compare all installed modules
with the expected hashes. The installer checks the three replacement modules,
the original msm_kgsl, vendor_boot and DTBO before it touches boot. A missing
vendor mount also prevents installation. The first-stage vendor_boot module lists
do not request these three modules. The port also carries older copies in the
ramdisk. Confirm at runtime that the intended vendor modules load and no later
overlay replaces them.

Cold-boot resets involving the SMMU and NoC remain under investigation. The
module pairing corrects a separate incompatibility. Preserve working recovery
and backups of the complete boot, vendor, vendor_boot and DTBO set.
