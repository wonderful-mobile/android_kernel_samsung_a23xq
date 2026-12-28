#!/usr/bin/env bash
# External modules for the 5.4.254 SM-A236E test. Run in the kernel build shell.
set -euo pipefail
root=$(git rev-parse --show-toplevel)
source_dir=$(realpath "${1:?supply external source tree}")
out=$(realpath "${2:?supply the completed kernel output directory}")
test "$(git -C "$source_dir" rev-parse HEAD)" = df3761391be33b7faed23a7b80522c3a9cdf4abe
git -C "$source_dir" diff --exit-code HEAD -- drivers/samsung/knox/hdm drivers/staging techpack/datarmnet techpack/datarmnet-ext
grep -qx CONFIG_MODVERSIONS=y "$out/.config"
grep -qx '# CONFIG_IP6_NF_NAT is not set' "$out/.config"
grep -qw module_layout "$out/Module.symvers"
release=$(cat "$out/include/config/kernel.release")
[[ "$release" = 5.4.254-wonderful-0.9.5-* ]]
compile_vendor() {
    make -C "$root" O="$out" ARCH=arm64 LLVM=1 LLVM_IAS=1 \
        CROSS_COMPILE=aarch64-linux-gnu- CROSS_COMPILE_ARM32=arm-linux-gnueabi- \
        CLANG_TRIPLE=aarch64-linux-gnu- KCFLAGS=-w HOSTCC=gcc HOSTCXX=g++ \
        -j"${JOBS:-12}" LOCALVERSION="${release#5.4.254}" "$@" modules
}
core="$source_dir/techpack/datarmnet/core"
wlan="$source_dir/drivers/staging/qcacld-3.0"
compile_vendor M="$core" EXTRA_CFLAGS="-I$core"
for sub in shs offload; do
    compile_vendor M="$source_dir/techpack/datarmnet-ext/$sub" \
        RMNET_CORE_INC_DIR="$core" KBUILD_EXTRA_SYMBOLS="$core/Module.symvers"
done
compile_vendor M="$source_dir/drivers/samsung/knox/hdm" CONFIG_HDM=m
# This firmware stores both INI and MAC configuration directly in wlan/qca_cld.
compile_vendor M="$wlan" WLAN_ROOT="$wlan" MODNAME=wlan \
    CONFIG_QCA_CLD_WLAN=m CONFIG_QCA_CLD_WLAN_PROFILE=default
grep -aq 'wlan/qca_cld/WCNSS_qcom_cfg.ini' "$wlan/wlan.ko"
