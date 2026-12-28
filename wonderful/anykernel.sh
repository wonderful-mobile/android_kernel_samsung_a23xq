### AnyKernel3 script for Wonderful Kernel (Samsung Galaxy A23 5G, a23xq)
## For stock One UI, GSIs and One UI ports on the Android 14 vendor. Not for
## device-specific AOSP ROMs (e.g. LineageOS for a23xq).
## No Android version check: GSIs can report a newer Android version than the vendor.
## Based on AnyKernel3 by osm0sis @ xda-developers

### AnyKernel setup
# global properties
properties() { '
kernel.string=Wonderful Kernel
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
# boot shell variables
BLOCK=/dev/block/bootdevice/by-name/boot;
IS_SLOT_DEVICE=0;
RAMDISK_COMPRESSION=auto;
PATCH_VBMETA_FLAG=auto;

# import functions/variables and setup patching - see for reference (DO NOT REMOVE)
. tools/ak3-core.sh;

# Both vendor tracks report a23xq. Reject the known incompatible live
# 6.1 stack before modifying boot. Recovery may run its own kernel.
case "$(uname -r)" in
  6.1.*-android14-*-a23xq*)
    abort "This 5.4 ZIP cannot be used on the A23 6.1 vendor stack.";;
esac

ui_print " " "Wonderful Kernel is made for stock One UI, GSIs and One UI ports."
ui_print "Do not use it on device-specific AOSP ROMs such as LineageOS:" "they will not boot." " ";

# Only the kernel Image is replaced. The ramdisk (and any root already
# patched into it) is left exactly as it is.
. "$AKHOME/paired-check.sh" || abort "Missing A23 vendor check."
a23_check_stack /dev/block/mapper/vendor /dev/block/by-name ||
  abort "This test kernel requires the matching A23 5.4 vendor, vendor_boot and DTBO."
split_boot;
flash_boot;
## end boot install
