extract_checked() {
    unzip -p "$zip" "$1" >"$tmp/$1" && check "$tmp/$1" "$2" ||
        fail "Damaged or missing $1"
}
check_vendor() {
    # A full match is stronger than a read-only module check.
    [ "$vendor_before" != "$vendor_new" ] || return 0
    extract_checked modules.sha256 "$manifest_sha"
    mkdir "$tmp/vendor"
    mounted=yes
    mount -t f2fs -o ro,norecovery,nosuid,nodev,noexec "$(node vendor)" "$tmp/vendor" ||
        { mounted=no; fail "Cannot inspect modified vendor read-only"; }
    moddir=$tmp/vendor/lib/modules
    ok=no
    if [ "$(readlink -f "$moddir")" = "$moddir" ] && (
        cd "$moddir" || exit 1
        for file in rfkill.ko libarc4.ko tipc.ko msm_kgsl.ko; do
            [ -f "$file" ] && [ ! -L "$file" ] || exit 1
        done
        sha256sum -c "$tmp/modules.sha256"
    ); then ok=yes; fi
    umount "$tmp/vendor" || fail "Cannot unmount vendor"
    mounted=no
    [ "$ok" = yes ] || fail "Incompatible 6.1 vendor modules"
}
repack() {
    extract_checked magiskboot "$tool_sha"
    chmod 700 "$tmp/magiskboot"
    mkdir "$tmp/src" "$tmp/dst"
    cat "$(node boot)" >"$tmp/base.img"
    check "$tmp/base.img" "$boot_before" || fail "Boot changed"
    (
        set -e
        export PATCHVBMETAFLAG=false
        cd "$tmp/src"
        "$tmp/magiskboot" unpack -n "$tmp/base.img"
        strings kernel | grep -qF 'Linux version 6.1.145-android14-0-a23xq ' || exit 1
        [ -s ramdisk.cpio ] || exit 1
        cp "$tmp/Image" kernel
        "$tmp/magiskboot" repack "$tmp/base.img" "$tmp/boot.img"
        cd "$tmp/dst"
        "$tmp/magiskboot" unpack -n "$tmp/boot.img"
        check kernel "$image_sha" || exit 1
        cmp ramdisk.cpio "$tmp/src/ramdisk.cpio"
        # Only kernel_size may change in the Android v3 header.
        dd if="$tmp/base.img" of=before.hdr bs=1 skip=12 count=4084
        dd if="$tmp/boot.img" of=after.hdr bs=1 skip=12 count=4084
        cmp before.hdr after.hdr
    )
    [ "$(wc -c <"$tmp/boot.img")" -eq "$boot_size" ] || fail "Repacked boot size mismatch"
    boot_new=$(digest "$tmp/boot.img")
}
prepare_smart() {
    # Require a complete matching 5.4 pair. Never mix the namespace
    # kernel with the earlier vendor ABI, even with identical DTBO.
    if [ "$dtbo_before" = "$dtbo_old" ] && [ "$vendor_boot_before" = "$vendor_boot_old" ]; then
        case "$vendor_before/$boot_before" in
            "$vendor_old/$boot_old"|"$ds54_vendor/$ds54_boot")
                ui "Matched 5.4. Migrating all four partitions"
                return ;;
            *) fail "Unrecognized or mixed 5.4 kernel and vendor" ;;
        esac
    fi
    [ "$dtbo_before" = "$dtbo_new" ] && [ "$vendor_boot_before" = "$vendor_boot_new" ] ||
        fail "Unknown stack. Need the exact paired 5.4 set or compatible 6.1 vendor_boot and DTBO"
    ui "Checking installed 6.1 vendor and boot"
    check_vendor
    parts=boot
    vendor_new=$vendor_before
    extract_checked Image "$image_sha"
    # Require a raw A23 kernel and a preserved boot header.
    repack
    if [ "$boot_before" = "$boot_new" ]; then
        ui "Already installed. No changes. Previous backup retained."
        exit 0
    fi
    ui "Compatible 6.1. Keeping vendor, vendor_boot, DTBO and ramdisk"
}
