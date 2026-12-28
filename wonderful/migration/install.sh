#!/sbin/sh
set -eu
umask 077
# CONFIG
out=/proc/self/fd/$2
zip=$3
parts="vendor dtbo vendor_boot boot"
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
    for part in $parts; do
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
    [ "$free" -gt 1500000 ]
}
storage() {
    for base in /data/adb /external_sd /usb_otg; do
        mountpoint=$base
        [ "$base" != /data/adb ] || mountpoint=/data
        awk -v m="$mountpoint" '$2==m && $1 ~ /^\/dev\/block\// {ok=1} END{exit !ok}' /proc/mounts || continue
        [ -d "$base" ] && [ "$(readlink -f "$base")" = "$base" ] && space "$base" || continue
        save=$(mktemp -d "$base/Wonderful-A23.XXXXXX") && return 0
    done
    fail "Mount writable data with /data/adb or external storage with 1.5 GiB free"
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
    eval "old=\${${part}_old}"
    if [ "$mode" != restore ]; then
        [ "$before" = "$old" ] || fail "Expected paired 5.4 $part"
    fi
    ui "Checking $part payload"
    unzip -p "$zip" "$part.img" >"$tmp/$part.img" || fail "Extraction failed"
    eval "hash=\${${part}_new}"
    check "$tmp/$part.img" "$hash" || fail "Damaged $part payload"
done
storage
ui "Saving all four partitions in $save"
for part in $parts; do
    eval "hash=\${${part}_before}"
    cat "$(node "$part")" >"$save/$part.img" || fail "Backup failed"
    printf '%s  %s.img\n' "$hash" "$part" >>"$save/SHA256SUMS"
done
sync
preflight
for part in $parts; do
    eval "hash=\${${part}_before}"
    check "$save/$part.img" "$hash" && check "$(node "$part")" "$hash" || fail "Backup mismatch"
done
ui "Backup verified"
armed=yes
for part in $parts; do
    eval "hash=\${${part}_new}"
    ui "Writing and verifying $part"
    write_image "$tmp/$part.img" "$(node "$part")" "$hash" || fail "Failed writing $part"
done
for part in $parts; do
    eval "hash=\${${part}_new}"
    check "$(node "$part")" "$hash" || fail "Final readback failed"
done
armed=no
ui "All four partitions verified. Backup at $save"
