#!/sbin/sh
set -eu
umask 077
# CONFIG
out=/proc/self/fd/$2
zip=$3
all="vendor dtbo vendor_boot boot"
parts=$all
mounted=no
pending=
# SMART
tmp=/tmp/wonderful-a23
ui() { printf 'ui_print %s\nui_print\n' "$*" >>"$out"; }
fail() { ui "STOP: $*"; exit 1; }
check() {
    result=$(sha256sum "$1") || return 1
    [ "${result%% *}" = "$2" ]
}
node() {
    if [ "$1" = vendor ]; then echo /dev/block/mapper/vendor
    else echo /dev/block/by-name/"$1"; fi
}
preflight() {
    [ "$(getprop ro.twrp.version)" = 3.7.1_12-0 ] &&
    [ "$(getprop ro.product.device)" = a23xq ] &&
    [ "$(getprop ro.boot.bootloader)" = A236EXXSHEZI1 ] ||
        fail "Unsupported recovery or firmware"
    check /dev/block/by-name/recovery 0dad92ded5c40d336b4c76f61d0116886eb2041f77122290c0e73ceda14421c2 ||
        fail "Recovery mismatch"
    [ "$(cat /sys/class/power_supply/battery/capacity)" -ge 50 ] || fail "Charge to 50% first"
    for part in $all; do
        dev=$(node "$part")
        [ -b "$dev" ] || fail "Missing $part"
        real=$(readlink -f "$dev")
        case "$part:$real" in
            vendor:/dev/block/dm-*) [ "$(cat /sys/block/"${real##*/}"/dm/name)" = vendor ] || fail "Wrong vendor" ;;
            dtbo:/dev/block/sda34|vendor_boot:/dev/block/sda27|boot:/dev/block/sda25) ;;
            *) fail "Wrong block device for $part" ;;
        esac
        id=$(cat /sys/class/block/"${real##*/}"/dev)
        awk -v id="$id" '$3==id || $5=="/vendor" {bad=1} END {exit bad || !NR}' /proc/self/mountinfo ||
            fail "Unmount vendor and target partitions"
        eval "size=\${${part}_size}"
        [ "$(blockdev --getro "$dev")" = 0 ] &&
        [ "$(blockdev --getsize64 "$dev")" = "$size" ] || fail "Invalid $part size or access"
    done
}
space() {
    free=$(df -Pk "$1" | awk 'END{print $4}')
    needed=1500000
    [ "$parts" != boot ] || needed=160000
    [ "$free" -gt "$needed" ]
}
mounted_base() {
    mountpoint=$1
    [ "$1" != /data/adb ] || mountpoint=/data
    awk -v m="$mountpoint" '$2==m && $1 ~ /^\/dev\/block\// {ok=1} END{exit !ok}' /proc/mounts
}
storage() {
    for base in /data/adb /external_sd /usb_otg; do
        mounted_base "$base" || continue
        [ -d "$base" ] && [ "$(readlink -f "$base")" = "$base" ] && space "$base" || continue
        save=$(mktemp -d "$base/Wonderful-A23.XXXXXX") && return 0
    done
    [ "$parts" != boot ] || fail "Need 160 MiB of writable backup storage"
    fail "Need 1.5 GiB on writable Data or external storage"
}
write_image() {
    check "$1" "$3" && dd if="$1" of="$2" bs=1048576 &&
        sync && blockdev --flushbufs "$2" && check "$2" "$3"
}
finish() {
    rc=$?
    trap - EXIT
    trap '' HUP INT TERM
    set +e
    if [ "$armed" = yes ]; then
        ui "Write failed. Restoring verified backup."
        rc=1
        bad=0
        for part in $parts; do
            eval "hash=\${${part}_before}"
            dev=$(node "$part")
            check "$dev" "$hash" || write_image "$save/$part.img" "$dev" "$hash" || bad=1
        done
        if [ "$bad" = 0 ]; then ui "Rollback verified"
        else ui "ROLLBACK FAILED. Stay in recovery. Backup at $save"; fi
    fi
    [ -z "$pending" ] || rm -f "$pending"
    if [ "$mounted" = yes ]; then umount "$tmp/vendor" || exit 1; fi
    rm -rf "$tmp"
    exit "$rc"
}
ui "Wonderful A23 0.9.5 NoMount / $mode"
preflight
[ "$(awk '/MemAvailable/ {print $2}' /proc/meminfo)" -gt 2100000 ] || fail "Insufficient free RAM"
mkdir "$tmp" || fail "Another install or stale staging directory"
armed=no
trap finish EXIT
trap 'exit 1' HUP INT TERM
for part in $parts; do
    dev=$(node "$part")
    before=$(sha256sum "$dev")
    before=${before%% *}
    eval "${part}_before=\$before"
done
case "$mode" in
    smart|previous)
        init_index
        if [ "$mode" = smart ]; then prepare_smart; else prepare_previous; fi ;;
    restore) ;;
    *) for part in $all; do
           eval "a=\${${part}_before}; b=\${${part}_old}"
           [ "$a" = "$b" ] || fail "Expected paired 5.4 $part"
       done ;;
esac
for part in $parts; do
    ui "Checking $part payload"
    if [ "$mode" != previous ] && [ "$parts" != boot ]; then
        unzip -p "$zip" "$part.img" >"$tmp/$part.img" || fail "Extraction failed"
    fi
    eval "hash=\${${part}_new}; size=\${${part}_size}"
    [ "$(wc -c <"$tmp/$part.img")" -eq "$size" ] &&
        check "$tmp/$part.img" "$hash" || fail "Damaged $part payload"
done
storage
ui "Saving $parts in $save"
for part in $parts; do
    eval "hash=\${${part}_before}"
    cat "$(node "$part")" >"$save/$part.img" || fail "Backup failed"
    printf '%s  %s.img\n' "$hash" "$part" >>"$save/SHA256SUMS"
done
if [ "$mode" = smart ]; then
    record_transaction >"$tmp/transaction"
    receipt=$(digest "$tmp/transaction")
    cat "$tmp/transaction" >"$save/transaction"
    printf '%s %s\n' "$save" "$receipt" >"$pending"
    cat "$tmp/history" >>"$pending"
fi
sync
preflight
if [ "$mode" = smart ]; then
    check "$save/transaction" "$receipt" || fail "Backup receipt mismatch"
fi
for part in $all; do
    eval "hash=\${${part}_before}"
    check "$(node "$part")" "$hash" || fail "Unexpected change to $part"
    if [ "$parts" != boot ] || [ "$part" = boot ]; then
        check "$save/$part.img" "$hash" || fail "Backup mismatch"
    fi
done
ui "Backup verified"
armed=yes
for part in $parts; do
    eval "hash=\${${part}_new}"
    ui "Writing and verifying $part"
    write_image "$tmp/$part.img" "$(node "$part")" "$hash" || fail "Failed writing $part"
done
for part in $all; do
    eval "hash=\${${part}_new}"
    check "$(node "$part")" "$hash" || fail "Final readback failed"
done
if [ -n "$pending" ]; then
    trap '' HUP INT TERM
    mv -f "$pending" "$index" || fail "Could not commit backup index"
fi
armed=no
sync
ui "All four partitions verified. Backup at $save"
