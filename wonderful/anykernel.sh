### AnyKernel3 script for Wonderful Kernel 6.1.145 (Samsung Galaxy A23 5G, a23xq)
## Requires MOMSTEALER16 Linux 6.1.145 vendor.img, vendor_boot.img, and dtbo.img
## installed first on One UI 6.1 (Android 14).
## Based on AnyKernel3 by osm0sis @ xda-developers

### AnyKernel setup
properties() { '
kernel.string=Wonderful Kernel 0.9.5 (Linux 6.1.145) by Phapoom Saksri (blueskychan-dev)
do.devicecheck=1
do.modules=0
do.systemless=1
do.cleanup=1
do.cleanuponabort=0
device.name1=a23xq
device.name2=
supported.versions=
supported.patchlevels=
supported.vendorpatchlevels=
'; } # end properties

### AnyKernel install
BLOCK=/dev/block/bootdevice/by-name/boot;
IS_SLOT_DEVICE=0;
RAMDISK_COMPRESSION=auto;
PATCH_VBMETA_FLAG=auto;

. tools/ak3-core.sh;

ui_print " " "Wonderful Kernel 6.1.145 Experimental for Galaxy A23 5G (a23xq)."
ui_print "Requires 6.1.145 vendor.img, vendor_boot.img, and dtbo.img first!" " ";

. "$AKHOME/check-vendor.sh"
check_a23_vendor /vendor/lib/modules "$AKHOME/modules.sha256" /dev/block/by-name ||
    abort "A23 6.1 vendor mismatch or vendor not mounted. Install the matching signed module set before updating boot."

split_boot;
flash_boot;
