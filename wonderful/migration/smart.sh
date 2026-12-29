# Smart installer helpers. Only fixed, validated partition names reach eval.
digest() {
    sum=$(sha256sum "$1") || return 1
    printf '%s\n' "${sum%% *}"
}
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
# Keep the small restore index on private data, including when images are external.
init_index() {
    data=/data/adb
    [ "$(readlink -f "$data")" = "$data" ] && [ -d "$data" ] &&
        mounted_base "$data" || fail "Mount decrypted Data for the backup index"
    serial=$(getprop ro.boot.serialno)
    [ -n "$serial" ] || serial=$(getprop ro.serialno)
    case "$serial" in ''|unknown|*[!a-zA-Z0-9_-]*) fail "No device identity" ;; esac
    index=$data/.wonderful-a23-$serial
    [ ! -L "$index" ] || fail "Unsafe restore index"
    pending=$(mktemp "$data/.wonderful-pending.XXXXXX") || fail "Data not writable"
    if [ -e "$index" ]; then
        [ -f "$index" ] || fail "Invalid restore index"
        [ "$(wc -c <"$index")" -lt 65536 ] || fail "Restore history too large"
        cat "$index" >"$tmp/history"
    else
        : >"$tmp/history"
    fi
}
prepare_previous() {
    IFS=' ' read -r backup receipt <"$tmp/history" || fail "No previous smart installation on this phone"
    base=${backup%/*}
    case "$base" in /data/adb|/external_sd|/usb_otg) ;; *) fail "Invalid backup location" ;; esac
    case "${backup##*/}" in Wonderful-A23.??????) ;; *) fail "Invalid backup directory" ;; esac
    mounted_base "$base" && [ "$(readlink -f "$backup")" = "$backup" ] ||
        fail "Mount the original backup storage"
    check "$backup/transaction" "$receipt" || fail "Missing or damaged backup receipt"
    scope=$(head -n 1 "$backup/transaction")
    case "$scope" in boot) parts=boot ;; full) ;; *) fail "Invalid backup scope" ;; esac
    for part in $all; do
        pair=$(awk -v p="$part" 'NR>1 && NF==3 && $1==p {print $2, $3}' "$backup/transaction")
        prior=${pair% *}
        expected=${pair#* }
        eval "current=\${${part}_before}"
        [ "$current" = "$expected" ] || fail "Current $part differs from recorded installation"
        eval "${part}_new=\$prior"
    done
    ui "Restoring $parts from $backup"
    for part in $parts; do
        [ -f "$backup/$part.img" ] && [ ! -L "$backup/$part.img" ] || fail "Missing backup image"
        cat "$backup/$part.img" >"$tmp/$part.img"
    done
    sed '1d' "$tmp/history" >"$pending"
}
record_transaction() {
    if [ "$parts" = boot ]; then echo boot; else echo full; fi
    for part in $all; do
        eval "a=\${${part}_before}; b=\${${part}_new}"
        echo "$part $a $b"
    done
}
