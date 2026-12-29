#!/usr/bin/env bash
#
# Wonderful Kernel build script.
#
#   ./build.sh                       # vanilla kernel
#   ./build.sh --root ksun           # with KernelSU-Next
#   ./build.sh --root sukisu --susfs # with SukiSU and SUSFS
#
# Run "./build.sh --help" for every option. New to this? Use ./run.sh, which
# asks a few questions and calls this script for you.
#
# Root drivers and SUSFS are added only for the duration of the build: the
# script applies them to the source tree, builds, and removes them again, so
# the git tree stays clean.

set -Eeuo pipefail

SRC="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
cd "$SRC"

# shellcheck source=wonderful/device.conf
. wonderful/device.conf

# ---------------------------------------------------------------- settings --

CLANG_NAME="clang-r416183b1" # Android clang 12.0.7, same as CI
CLANG_URL="https://android.googlesource.com/platform/prebuilts/clang/host/linux-x86/+archive/refs/heads/android12L-security-release/${CLANG_NAME}.tar.gz"
TOOLCHAIN_DIR="${TOOLCHAIN_DIR:-$HOME/.cache/wonderful/toolchains}"

AK3_REPO="https://github.com/osm0sis/AnyKernel3"
AK3_REF="${AK3_REF:-41f04bdb4ee30a44e429c2c1131d5e8bb32b15f1}"

# Root drivers, pinned to reviewed commits. Override with e.g. KSUN_REF=legacy.
KSUN_REPO="${KSUN_REPO:-https://github.com/KernelSU-Next/KernelSU-Next}"
KSUN_REF="${KSUN_REF:-e5f5ec998de88b9fc43c62cff8f7ae12d3f4800a}" # legacy branch
BAKASU_REPO="https://github.com/Baka-SU/BakaSU"
BAKASU_REF="${BAKASU_REF:-5a0e8dd6cbfe62690d8060a3c3e98d35fe686eac}" # v1.0.0 (UAPI 7), SUSFS built in
SUKISU_REPO="https://github.com/SukiSU-Nova/SukiSU-Nova"
SUKISU_REF="${SUKISU_REF:-4bec532dd447e2852aa8932afa768255350c103a}" # builtin, v3.0.0
# SUSFS-enabled KernelSU-Next driver, used with --susfs. SukiSU and BakaSU
# have SUSFS built in.
KSUN_SUSFS_REPO="${KSUN_SUSFS_REPO:-https://github.com/sidex15/KernelSU-Next}"
KSUN_SUSFS_REF="${KSUN_SUSFS_REF:-d999a2aff11575c6e2f520129ecffb7c6058fb02}" # legacy-susfs-v2

SUSFS_CONFIGS="KSU_SUSFS KSU_SUSFS_SUS_PATH KSU_SUSFS_SUS_MOUNT KSU_SUSFS_SUS_KSTAT
KSU_SUSFS_SPOOF_UNAME KSU_SUSFS_ENABLE_LOG KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS
KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG KSU_SUSFS_OPEN_REDIRECT KSU_SUSFS_SUS_MAP"

OUT="$SRC/out"
if [ "${DROIDSPACES:-0}" = 1 ]; then OUT="$SRC/out-droidspaces"; fi
DIST="$SRC/dist"
WORK="$SRC/.wonderful" # git-ignored cache for drivers and AnyKernel3

ROOT="none"
SUSFS=false
LTO="${LTO:-none}"
JOBS="$(nproc)"
CLEAN=false
PACKAGE=true
CLEANUP_ONLY=false

# ----------------------------------------------------------------- helpers --

if [ -t 1 ]; then
	C_INFO=$'\e[1;34m' C_OK=$'\e[1;32m' C_ERR=$'\e[1;31m' C_OFF=$'\e[0m'
else
	C_INFO="" C_OK="" C_ERR="" C_OFF=""
fi
info() { echo "${C_INFO}==>${C_OFF} $*"; }
ok() { echo "${C_OK}==>${C_OFF} $*"; }
die() { echo "${C_ERR}error:${C_OFF} $*" >&2; exit 1; }

usage() {
	cat <<EOF
Wonderful Kernel build script for the $DEVICE_NAME ($DEVICE)

Usage: ./build.sh [options]

  -r, --root NAME     root manager built into the kernel:
                        none    no root (default)
                        ksun    KernelSU-Next
                        sukisu  SukiSU
                        bakasu  BakaSU
  -s, --susfs         add SUSFS (only with: $SUSFS_SUPPORTED)
  -j, --jobs N        parallel jobs (default: $(nproc))
      --lto MODE      none, thin or full (default: none)
      --clean         delete out/ before building
      --no-zip        build the kernel only, skip the flashable zip
      --cleanup       only remove a root driver left by an interrupted build
  -h, --help          show this help

The flashable zip is written to dist/.
DROIDSPACES=1 requires --no-zip and uses out-droidspaces/.
This experimental configuration requires rebuilt vendor modules.

Environment overrides: KSUN_REF, SUKISU_REF, AK3_REF, TOOLCHAIN_DIR,
KBUILD_BUILD_USER, KBUILD_BUILD_HOST.
EOF
}

has_word() { [[ " $1 " == *" $2 "* ]]; }

# --------------------------------------------------------------- arguments --

while [ $# -gt 0 ]; do
	case "$1" in
	-r | --root) ROOT="${2:-}"; shift 2 ;;
	--root=*) ROOT="${1#*=}"; shift ;;
	-s | --susfs) SUSFS=true; shift ;;
	-j | --jobs) JOBS="${2:-}"; shift 2 ;;
	--lto) LTO="${2:-}"; shift 2 ;;
	--clean) CLEAN=true; shift ;;
	--no-zip) PACKAGE=false; shift ;;
	--cleanup) CLEANUP_ONLY=true; shift ;;
	-h | --help) usage; exit 0 ;;
	*) usage; die "unknown option: $1" ;;
	esac
done

has_word "$ROOT_SUPPORTED" "$ROOT" || die "unknown root manager '$ROOT' (choose: $ROOT_SUPPORTED)"
if $SUSFS && ! has_word "$SUSFS_SUPPORTED" "$ROOT"; then
	die "SUSFS needs one of these root managers: $SUSFS_SUPPORTED"
fi
[[ "$JOBS" =~ ^[0-9]+$ ]] || die "--jobs needs a number"
has_word "none thin full" "$LTO" || die "--lto must be none, thin or full"

case "$ROOT" in
none) VARIANT="Vanilla" ;;
ksun) VARIANT="KernelSU-Next" ;;
sukisu) VARIANT="SukiSU" ;;
bakasu) VARIANT="BakaSU" ;;
esac
$SUSFS && VARIANT="$VARIANT-SUSFS"

# ------------------------------------------------------------- environment --

if [ "${DROIDSPACES:-0}" = 1 ] && $PACKAGE; then die "Droidspaces needs matching vendor modules. Use --no-zip"; fi
# On NixOS, re-run inside the FHS environment from shell.nix so Android's
# prebuilt clang works.
if ! $CLEANUP_ONLY && [ -z "${WONDERFUL_FHS:-}" ] && [ -e /etc/NIXOS ]; then
	if [ -n "${WONDERFUL_FHS_CMD:-}" ]; then
		exec "$WONDERFUL_FHS_CMD" -c "$(printf '%q ' "$SRC/build.sh" "$@" \
			--root "$ROOT" $($SUSFS && echo --susfs) --jobs "$JOBS" --lto "$LTO" \
			$($CLEAN && echo --clean) $($PACKAGE || echo --no-zip))"
	fi
	die "on NixOS, run this from the Nix shell: nix-shell --run './build.sh ...'"
fi

$CLEANUP_ONLY || for tool in bc bison flex make perl python3 git curl zip cpio; do
	command -v "$tool" >/dev/null || die "missing '$tool'. Install the build dependencies (see README) or use nix-shell."
done

fetch_toolchain() {
	local dir="$TOOLCHAIN_DIR/$CLANG_NAME"
	if [ ! -x "$dir/bin/clang" ]; then
		info "Downloading Android clang ($CLANG_NAME, about 1.4 GB once)"
		mkdir -p "$dir.tmp"
		curl -fL --retry 3 "$CLANG_URL" | tar -xz -C "$dir.tmp"
		rm -rf "$dir" && mv "$dir.tmp" "$dir"
	fi
	export PATH="$dir/bin:$PATH"
}

# Clone (or update) a git repo into the cache and check out a pinned ref.
# A full (blobless) clone is used because the root drivers compute their
# version number from the commit count.
fetch_repo() { # fetch_repo <url> <ref> <dir>
	local url="$1" ref="$2" dir="$3"
	if [ ! -d "$dir/.git" ]; then
		git clone --quiet --filter=blob:none "$url" "$dir"
	fi
	# Drop fixes applied by an earlier build (see patches/driver/).
	git -C "$dir" reset --quiet --hard
	git -C "$dir" clean --quiet -fd
	if ! git -C "$dir" checkout --quiet --detach "$ref" 2>/dev/null; then
		git -C "$dir" fetch --quiet --tags origin
		git -C "$dir" checkout --quiet --detach "$ref" ||
			git -C "$dir" checkout --quiet --detach "origin/$ref"
	fi
}

# ------------------------------------------------- temporary tree changes --

APPLIED_PATCHES=()
DRIVER_LINKED=false
DRIVER_REF=""

restore_tree() {
	local i
	for ((i = ${#APPLIED_PATCHES[@]} - 1; i >= 0; i--)); do
		git apply -R "${APPLIED_PATCHES[i]}" || echo "warning: could not revert ${APPLIED_PATCHES[i]}" >&2
	done
	APPLIED_PATCHES=()
	if $DRIVER_LINKED || [ -L drivers/kernelsu ]; then
		rm -f drivers/kernelsu
		sed -i '/^obj-\$(CONFIG_KSU) += kernelsu\/$/d' drivers/Makefile
		sed -i '/^source "drivers\/kernelsu\/Kconfig"$/d' drivers/Kconfig
		DRIVER_LINKED=false
	fi
}
trap restore_tree EXIT
# Ctrl+C or a kill should clean up too.
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

apply_patch_dir() { # apply_patch_dir <dir>
	local p
	[ -d "$1" ] || return 0
	for p in "$1"/*.patch; do
		[ -e "$p" ] || continue
		info "Applying ${p#"$SRC"/}"
		git apply --check "$p" 2>/dev/null ||
			die "${p#"$SRC"/} does not apply cleanly. See the failed files with: git apply --check -v ${p#"$SRC"/}"
		git apply "$p"
		APPLIED_PATCHES+=("$p")
	done
}

setup_root() {
	local url ref drv="$ROOT"
	case "$ROOT" in
	none) return 0 ;;
	ksun) url="$KSUN_REPO" ref="$KSUN_REF" ;;
	sukisu) url="$SUKISU_REPO" ref="$SUKISU_REF" ;;
	bakasu) url="$BAKASU_REPO" ref="$BAKASU_REF" ;;
	esac
	# KernelSU-Next needs a separate SUSFS-enabled driver unless KSUN_USE_SAME_SUSFS=1.
	if $SUSFS; then
		case "$ROOT" in
		ksun)
			if [ "${KSUN_USE_SAME_SUSFS:-0}" != "1" ]; then
				url="$KSUN_SUSFS_REPO" ref="$KSUN_SUSFS_REF" drv="ksun-susfs"
			fi
			;;
		esac
	fi
	DRIVER_REF="$url@$ref"

	if [ "$ROOT" = ksun ]; then
		export KSU_VERSION_OVERRIDE="${KSU_VERSION_OVERRIDE:-33355}"
		if $SUSFS; then
			export KSU_VERSION_TAG_OVERRIDE="${KSU_VERSION_TAG_OVERRIDE:-v3.4.2-susfs}"
		else
			export KSU_VERSION_TAG_OVERRIDE="${KSU_VERSION_TAG_OVERRIDE:-v3.4.2}"
		fi
	fi

	info "Fetching $VARIANT driver ($drv @ ${ref:0:12})"
	fetch_repo "$url" "$ref" "$WORK/root/$drv"

	# Small fixes to the driver itself, e.g. for building on older kernels.
	local p
	for p in "$SRC/wonderful/patches/driver/$drv"/*.patch; do
		[ -e "$p" ] || continue
		info "Applying ${p#"$SRC"/} to the driver"
		git -C "$WORK/root/$drv" apply "$p" || die "${p#"$SRC"/} does not apply to $drv @ ${ref:0:12}"
	done

	ln -sfn "../.wonderful/root/$drv/kernel" drivers/kernelsu
	printf 'obj-$(CONFIG_KSU) += kernelsu/\n' >>drivers/Makefile
	printf 'source "drivers/kernelsu/Kconfig"\n' >>drivers/Kconfig
	DRIVER_LINKED=true

	local kver
	kver="$(make -s kernelversion | cut -d. -f1-2)"
	if $SUSFS; then
		apply_patch_dir "$SRC/wonderful/patches/susfs/$kver"
		apply_patch_dir "$SRC/wonderful/patches/root/$ROOT-susfs"
	else
		apply_patch_dir "$SRC/wonderful/patches/root/$ROOT"
	fi
}

# ------------------------------------------------------------------- build --

MAKE_ARGS=(
	-C "$SRC" O="$OUT" ARCH=arm64
	LLVM=1 LLVM_IAS=1
	CROSS_COMPILE=aarch64-linux-gnu- CROSS_COMPILE_ARM32=arm-linux-gnueabi-
	CLANG_TRIPLE=aarch64-linux-gnu-
	KCFLAGS=-w CONFIG_SECTION_MISMATCH_WARN_ONLY=y CONFIG_BUILD_ARM64_DT_OVERLAY=y
	LOCALVERSION="-wonderful-$PROJECT_VERSION-$VARIANT"
)
# Inside the Nix FHS shell, host tools are built with gcc (Android clang
# cannot find the host C runtime there). The kernel itself still uses clang.
[ -n "${WONDERFUL_FHS:-}" ] && MAKE_ARGS+=(HOSTCC=gcc HOSTCXX=g++)

kconfig() { "$SRC/scripts/config" --file "$OUT/.config" "$@"; }

configure() {
	info "Configuring ($DEFCONFIG)"
	make "${MAKE_ARGS[@]}" "$DEFCONFIG" >/dev/null

	case "$ROOT" in
	none) ;;
	ksun) kconfig --enable KSU --enable KSU_MANUAL_HOOK ;;
	sukisu) kconfig --enable KSU --disable KPM ;;
	bakasu)
		# BakaSU picks its hook method in a choice: manual, or SUSFS inline hooks.
		if $SUSFS; then
			kconfig --enable KSU --disable KSU_MANUAL_HOOK --disable KSU_TRACEPOINT_HOOK --enable KSU_SUSFS
		else
			kconfig --enable KSU --disable KSU_TRACEPOINT_HOOK --enable KSU_MANUAL_HOOK
		fi
		;;
	esac

	local c
	if $SUSFS; then
		for c in $SUSFS_CONFIGS; do kconfig --enable "$c"; done
		# SUSFS v2 leaves unmounting to the root driver itself.
		kconfig --disable KSU_SUSFS_TRY_UMOUNT
	elif [ "$ROOT" = sukisu ]; then
		kconfig --disable KSU_SUSFS
	fi

	case "$LTO" in
	thin) kconfig --disable LTO_NONE --enable LTO_CLANG --enable THINLTO ;;
	full) kconfig --disable LTO_NONE --enable LTO_CLANG --disable THINLTO ;;
	esac

	if [ "${DROIDSPACES:-0}" = 1 ]; then
		while IFS= read -r option; do
			option=${option#CONFIG_}
			kconfig --enable "${option%=y}"
		done < wonderful/droidspaces.config
	fi
	make "${MAKE_ARGS[@]}" olddefconfig >/dev/null
	grep -qx "CONFIG_NOMOUNT=y" "$OUT/.config" || die "NoMount must be built in"

	if [ "${DROIDSPACES:-0}" = 1 ]; then
		while IFS= read -r option; do
			grep -Fqx "$option" "$OUT/.config" || die "Droidspaces requires $option"
		done < wonderful/droidspaces.config
		for option in SYSVIPC IP6_NF_NAT; do
			grep -qx "# CONFIG_$option is not set" "$OUT/.config" ||
				die "FCM-5 requires CONFIG_$option disabled"
		done
		grep -qx 'CONFIG_SCHED_WALT=y' "$OUT/.config" || die "A23 requires WALT"
	fi

	# Fail early if a requested option did not survive olddefconfig.
	if [ "$ROOT" != none ]; then
		grep -q '^CONFIG_KSU=y' "$OUT/.config" || die "CONFIG_KSU could not be enabled"
	fi
	if $SUSFS; then
		grep -q '^CONFIG_KSU_SUSFS=y' "$OUT/.config" || die "CONFIG_KSU_SUSFS could not be enabled"
	fi
}

package() {
	local ak3="$WORK/AnyKernel3" stage="$OUT/ak3" sha release name
	info "Packing flashable zip"
	fetch_repo "$AK3_REPO" "$AK3_REF" "$ak3"

	rm -rf "$stage" && mkdir -p "$stage" "$DIST"
	cp -r "$ak3"/tools "$ak3"/META-INF "$stage"/
	cp "$ak3"/LICENSE "$stage"/ 2>/dev/null || true
	cp wonderful/anykernel.sh wonderful/paired-check.sh "$stage"/
	cp "$OUT/arch/arm64/boot/Image" "$stage"/

	release="$(cat "$OUT/include/config/kernel.release")"
	sed -i "s|^kernel.string=.*|kernel.string=Wonderful Kernel $PROJECT_VERSION ($VARIANT) $release|" "$stage"/anykernel.sh

	sha="$(git rev-parse --short HEAD 2>/dev/null || echo local)"
	if [ -f "$OUT/wonderful_build_info.txt" ]; then
		cp "$OUT/wonderful_build_info.txt" "$stage/build_info"
	fi
	name="Wonderful-$PROJECT_VERSION-Linux-5.4.254-$DEVICE-$VARIANT-$sha-NoMount.zip"
	rm -f "$DIST/$name" "$DIST/$name.sha256"
	(cd "$stage" && zip -qr9 "$DIST/$name" .)
	(cd "$DIST" && sha256sum "$name" > "$name.sha256")

	cat >"$DIST/${name%.zip}.txt" <<EOF
Wonderful Kernel $PROJECT_VERSION for $DEVICE_NAME ($DEVICE)
Variant:  $VARIANT
Kernel:   $release
Source:   $sha
Root:     $ROOT ${DRIVER_REF:-}
SUSFS:    $SUSFS
Built:    ${WONDERFUL_BUILD_DATE:-$(date -u +'%Y-%m-%d %H:%M UTC')}
EOF
	ok "Flashable zip: dist/$name"
}

generate_build_info() {
	local sha dev_name gh_user chan bdate url sign_key key_id sig
	sha="$(git rev-parse --short=8 HEAD 2>/dev/null || echo local)"
	dev_name="${WONDERFUL_DEVELOPER:-Phapoom Saksri}"
	gh_user="${WONDERFUL_GITHUB:-blueskychan-dev}"
	if [ "$ROOT" = sukisu ] || [ "$ROOT" = bakasu ]; then
		chan="${WONDERFUL_CHANNEL:-experimental}"
	else
		chan="${WONDERFUL_CHANNEL:-beta}"
	fi
	bdate="$(date '+%Y-%m-%d %H:%M %z')"
	WONDERFUL_BUILD_DATE="$bdate"
	url="${WONDERFUL_URL:-https://github.com/wonderful-mobile/android_kernel_samsung_a23xq/releases}"
	sign_key="${WONDERFUL_SIGNING_KEY:-$HOME/.config/wonderful/signing.key}"
	key_id="${WONDERFUL_KEY_ID:-blueskychan-dev}"
	sig=""
	if [ -f "$sign_key" ]; then
		if command -v openssl >/dev/null 2>&1; then
			sig="$(printf 'build_date=%s\nchannel=%s\ncommit=%s\ndeveloper=%s\ndevice=%s\ngithub=%s\nvariant=%s\nversion=%s\n' \
				"$bdate" "$chan" "$sha" "$dev_name" "$DEVICE" "$gh_user" "$VARIANT" "$PROJECT_VERSION" \
				| openssl dgst -sha256 -sign "$sign_key" | base64 -w0)"
		elif command -v nix-shell >/dev/null 2>&1; then
			sig="$(printf 'build_date=%s\nchannel=%s\ncommit=%s\ndeveloper=%s\ndevice=%s\ngithub=%s\nvariant=%s\nversion=%s\n' \
				"$bdate" "$chan" "$sha" "$dev_name" "$DEVICE" "$gh_user" "$VARIANT" "$PROJECT_VERSION" \
				| nix-shell -p openssl --run "openssl dgst -sha256 -sign '$sign_key' | base64 -w0")"
		fi
	fi
	{
		printf 'version=%s\n' "$PROJECT_VERSION"
		printf 'channel=%s\n' "$chan"
		printf 'developer=%s\n' "$dev_name"
		printf 'github=%s\n' "$gh_user"
		printf 'build_date=%s\n' "$bdate"
		printf 'commit=%s\n' "$sha"
		printf 'variant=%s\n' "$VARIANT"
		printf 'device=%s\n' "$DEVICE"
		if [ -n "$sig" ]; then
			printf 'key_id=%s\n' "$key_id"
			printf 'signature=%s\n' "$sig"
			info "Signed build_info with key_id=$key_id" >&2
		fi
		printf 'url=%s\n' "$url"
	} >"$OUT/wonderful_build_info.txt"
	{
		echo '/* Auto-generated by build.sh — embedded in .rodata, exposed only via root prctl supercall */'
		echo '#define WONDERFUL_BUILD_INFO_STR \'
		while IFS= read -r line; do
			printf '\t"%s\\n" \\\n' "$line"
		done <"$OUT/wonderful_build_info.txt"
		echo '	""'
	} >"$SRC/kernel/wonderful_build_info.h"
}

# -------------------------------------------------------------------- main --

export ARCH=arm64
export KBUILD_BUILD_USER="${KBUILD_BUILD_USER:-$(whoami)}"
export KBUILD_BUILD_HOST="${KBUILD_BUILD_HOST:-wonderful}"

if [ -L drivers/kernelsu ] || grep -q 'kernelsu' drivers/Makefile; then
	info "Removing a root driver left over from an earlier, interrupted build"
	restore_tree
fi
if $CLEANUP_ONLY; then
	ok "Source tree is clean"
	exit 0
fi

info "Wonderful Kernel $PROJECT_VERSION for $DEVICE_NAME: $VARIANT"
$CLEAN && { info "Cleaning out/"; rm -rf "$OUT"; }

fetch_toolchain
setup_root
configure
generate_build_info

info "Building with $JOBS jobs (clang $(clang --version | head -1 | grep -o 'clang version [0-9.]*' | cut -d' ' -f3))"
start=$SECONDS
make "${MAKE_ARGS[@]}" -j"$JOBS"
[ -f "$OUT/arch/arm64/boot/Image" ] || die "build finished but out/arch/arm64/boot/Image is missing"
# A readable payload alone does not prove the initcall has CFI instrumentation.
if grep -qx 'CONFIG_CFI_CLANG=y' "$OUT/.config" && grep -qx 'CONFIG_IKCONFIG_PROC=y' "$OUT/.config"; then
	grep -qw -- '-fsanitize=cfi' "$OUT/kernel/.configs_proc.o.cmd" ||
		die "Missing CFI instrumentation for the /proc/config.gz callbacks"
fi
scripts/extract-ikconfig "$OUT/arch/arm64/boot/Image" >"$OUT/embedded.config" || die "Cannot read embedded kernel configuration"
cmp -s "$OUT/.config" "$OUT/embedded.config" || die "Embedded kernel configuration differs from the build"
ok "Kernel built in $(((SECONDS - start) / 60))m $(((SECONDS - start) % 60))s: $(strings "$OUT/arch/arm64/boot/Image" | grep -m1 'Linux version' | cut -d' ' -f1-3)"

$PACKAGE && package
exit 0
