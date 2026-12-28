# The vendor image contains the 50 versioned modules for this private test.
# Check all three partitions before AnyKernel opens boot for modification.
a23_check_stack() {
    local vendor="$1" partitions="$2" sum
    sum=$(sha256sum "$vendor") || return 1
    [ "${sum%% *}" = c5414f72d8544afd0731f81c547ca1a5a34ab3dc18a84371026d95f1c2645ff8 ] || return 1
    sum=$(sha256sum "$partitions/vendor_boot") || return 1
    [ "${sum%% *}" = 2a9d782b539d21e43463f6f6564de94d4a8a12fb36e746ad4c8d2cef0a0f477f ] || return 1
    sum=$(sha256sum "$partitions/dtbo") || return 1
    [ "${sum%% *}" = d868cc107b0364483fb9d89018c5560406c5af7f98f672b1590d592f8c7728bc ]
}
