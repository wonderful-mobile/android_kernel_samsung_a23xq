# Smart installer helpers. Only fixed, validated partition names reach eval.
digest() {
    sum=$(sha256sum "$1") || return 1
    printf '%s\n' "${sum%% *}"
}
# PREPARE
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
