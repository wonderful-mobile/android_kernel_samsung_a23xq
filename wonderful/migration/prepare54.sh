prepare_smart() {
    if [ "$dtbo_before" = "$dtbo_new" ] && [ "$vendor_boot_before" = "$vendor_boot_new" ]; then
        case "$vendor_before/$boot_before" in
            "$vendor_new/$boot_new")
                ui "Already installed. No changes. Previous backup retained."
                exit 0 ;;
            "$vendor_old/$boot_old")
                ui "Matched earlier 5.4. Installing the paired 5.4 Droidspaces images"
                return ;;
            *) fail "Unrecognized or mixed 5.4 kernel and vendor" ;;
        esac
    fi
    [ "$dtbo_before" = "$dtbo_61" ] && [ "$vendor_boot_before" = "$vendor_boot_61" ] &&
        [ "$vendor_before" = "$vendor_61" ] || fail "Unknown vendor stack"
    case "$boot_before" in
        "$boot_61"|"$boot_ds61") ui "Matched 6.1. Migrating all four partitions to 5.4" ;;
        *) fail "Unknown 6.1 boot image" ;;
    esac
}
