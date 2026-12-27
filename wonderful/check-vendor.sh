# Run before split_boot. The modules come from the matched 6.1 vendor image.
# Do not try to replace modules on a mounted phone during a ZIP update.
check_a23_vendor() {
    local modules="$1" manifest="$2" partitions="$3"
    [ -r "$manifest" ] && [ -d "$modules" ] || return 1
    (cd "$modules" && sha256sum -c "$manifest") || return 1
    [ "$(sha256sum "$partitions/vendor_boot" | cut -d' ' -f1)" = "9e75facd72003563a22980d71162881233bbd089db0b44d68476defb3ec1821a" ] || return 1
    [ "$(sha256sum "$partitions/dtbo" | cut -d' ' -f1)" = "d851ff5d75283b92f75971586d9ce29dde74c49b5c0f2a3c3ff908e849f3108b" ] || return 1
}
