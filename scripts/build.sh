#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
LOCK="$ROOT/sources.lock"
OUT_DIR=${OUT_DIR:-"$ROOT/out"}
BUILD_ROOT=${BUILD_ROOT:-"$ROOT/.build"}
UBOOT_URL=${UBOOT_URL:-https://github.com/u-boot/u-boot.git}
UBOOT_REF=${UBOOT_REF:-$(awk -F= '$1 == "UBOOT_DEFAULT_REF" {print $2}' "$LOCK")}
UBOOT_CACHE=${UBOOT_CACHE:-}
CROSS_COMPILE=${CROSS_COMPILE:-aarch64-linux-gnu-}
CC=${CC:-"${CROSS_COMPILE}gcc"}
LK2ND_TOOLCHAIN_PREFIX=${LK2ND_TOOLCHAIN_PREFIX:-arm-none-eabi-}

lock_value() {
	awk -F= -v key="$1" '$1 == key {sub(/^[^=]*=/, ""); print; exit}' "$LOCK"
}

patch_dirs=(
	"$ROOT/patches/dependencies"
	"$ROOT/patches/gt510"
	"$ROOT/patches/msm8917"
	"$ROOT/patches/gtowifi"
)
patch_files=()
missing=()
optional_skips=()
for dir in "${patch_dirs[@]}"; do
	mapfile -t current < <(find "$dir" -maxdepth 1 -type f -name '*.patch' -print | sort)
	if ((${#current[@]} == 0)); then
		if [[ "$dir" == "$ROOT/patches/msm8917" ]]; then
			optional_skips+=("${dir#"$ROOT/"}")
		else
			missing+=("${dir#"$ROOT/"}")
		fi
	else
		patch_files+=("${current[@]}")
	fi
done
if ((${#missing[@]})); then
	printf 'Required patch series are missing; no source tree was changed:\n' >&2
	printf '  - %s (add original .patch files)\n' "${missing[@]}" >&2
	exit 1
fi

if ! git check-ref-format --branch "$UBOOT_REF" >/dev/null 2>&1 &&
	[[ ! "$UBOOT_REF" =~ ^[0-9a-fA-F]{40,64}$ ]]; then
	echo "UBOOT_REF must be a Git branch, tag, or full object ID: $UBOOT_REF" >&2
	exit 1
fi
cross_compiler="${CROSS_COMPILE##* }gcc"
if ! command -v "$cross_compiler" >/dev/null 2>&1; then
	echo "Missing cross compiler: $cross_compiler" >&2
	exit 1
fi
cc_command=${CC%% *}
if ! command -v "$cc_command" >/dev/null 2>&1; then
	echo "Missing C compiler command: $cc_command" >&2
	exit 1
fi
if ! command -v "${LK2ND_TOOLCHAIN_PREFIX}gcc" >/dev/null 2>&1; then
	echo "Missing lk2nd toolchain: ${LK2ND_TOOLCHAIN_PREFIX}gcc" >&2
	exit 1
fi

UBOOT_SRC="$BUILD_ROOT/u-boot-src"
LK2ND_SRC="$BUILD_ROOT/lk2nd-src"
UBOOT_BUILD="$BUILD_ROOT/u-boot-build"
mkdir -p "$BUILD_ROOT" "$OUT_DIR"
for path in "$UBOOT_SRC" "$LK2ND_SRC" "$UBOOT_BUILD"; do
	if [[ -e "$path" ]]; then
		echo "Refusing to overwrite existing build path: $path" >&2
		echo "Choose a fresh BUILD_ROOT; no existing files were removed." >&2
		exit 1
	fi
done

LOG="$OUT_DIR/build.log"
: > "$LOG"
run_logged() {
	"$@" 2>&1 | tee -a "$LOG"
}

printf 'UBOOT_REF=%s\n' "$UBOOT_REF" | tee -a "$LOG"
for dir in "${optional_skips[@]}"; do
	printf 'Skipping optional %s patches (reference-only series is not applied)\n' \
		"$dir" | tee -a "$LOG"
done
printf 'Cloning U-Boot from %s\n' "$UBOOT_URL" | tee -a "$LOG"
if [[ -n "$UBOOT_CACHE" ]]; then
	run_logged git clone --filter=blob:none --reference-if-able "$UBOOT_CACHE" \
		--no-checkout "$UBOOT_URL" "$UBOOT_SRC"
else
	run_logged git clone --filter=blob:none --no-checkout "$UBOOT_URL" "$UBOOT_SRC"
fi
# Keep history available so git am --3way can find the base blobs in patch index lines.
run_logged git -C "$UBOOT_SRC" fetch origin "$UBOOT_REF"
run_logged git -C "$UBOOT_SRC" checkout --detach FETCH_HEAD
UBOOT_COMMIT=$(git -C "$UBOOT_SRC" rev-parse HEAD)
if [[ "$UBOOT_REF" == "$(lock_value UBOOT_DEFAULT_REF)" &&
	"$UBOOT_COMMIT" != "$(lock_value UBOOT_DEFAULT_COMMIT)" ]]; then
	echo "Pinned default tag resolved to an unexpected commit: $UBOOT_COMMIT" >&2
	exit 1
fi
printf 'UBOOT_COMMIT=%s\n' "$UBOOT_COMMIT" | tee -a "$LOG"

for patch in "${patch_files[@]}"; do
	printf 'Applying %s\n' "${patch#"$ROOT/"}" | tee -a "$LOG"
	if ! git -C "$UBOOT_SRC" \
		-c user.name="U-Boot gtowifi build" \
		-c user.email="build@users.noreply.github.com" \
		-c commit.gpgsign=false am --3way "$patch" \
		2>&1 | tee -a "$LOG"; then
		echo "git am failed for $patch; unresolved paths:" >&2
		git -C "$UBOOT_SRC" diff --name-only --diff-filter=U >&2 || true
		git -C "$UBOOT_SRC" status --short >&2 || true
		echo "Resolve the conflict explicitly; no patch was skipped or auto-adjusted." >&2
		exit 1
	fi
done

missing_board_inputs=()
if [[ ! -s "$UBOOT_SRC/configs/gtowifi_defconfig" ]]; then
	missing_board_inputs+=("configs/gtowifi_defconfig")
fi
if [[ ! -s "$ROOT/patches/gtowifi/config.required" ]]; then
	missing_board_inputs+=("patches/gtowifi/config.required")
fi
if ((${#missing_board_inputs[@]})); then
	printf 'Board support is incomplete; refusing to start configuration/build:\n' >&2
	printf '  - %s\n' "${missing_board_inputs[@]}" >&2
	exit 1
fi

printf 'Configuring gtowifi U-Boot\n' | tee -a "$LOG"
run_logged make -C "$UBOOT_SRC" O="$UBOOT_BUILD" \
	CROSS_COMPILE="$CROSS_COMPILE" CC="$CC" gtowifi_defconfig
printf 'Building U-Boot\n' | tee -a "$LOG"
run_logged make -C "$UBOOT_SRC" O="$UBOOT_BUILD" \
	CROSS_COMPILE="$CROSS_COMPILE" CC="$CC" -j"$(nproc)"

mkdir -p "$OUT_DIR"
for artifact in u-boot.bin u-boot u-boot.dtb u-boot-gtowifi-android.img .config; do
	if [[ ! -s "$UBOOT_BUILD/$artifact" ]]; then
		echo "Expected build output missing or empty: $UBOOT_BUILD/$artifact" >&2
		exit 1
	fi
	cp "$UBOOT_BUILD/$artifact" "$OUT_DIR/$artifact"
done
version_header="$UBOOT_BUILD/include/generated/version_autogenerated.h"
if [[ ! -s "$version_header" ]]; then
	echo "U-Boot generated version header not found: $version_header" >&2
	exit 1
fi
UBOOT_VERSION=$(sed -nE \
	-e 's/^#define PLAIN_VERSION "([^"]+)".*/\1/p' \
	-e 's/^#define U_BOOT_VERSION "U-Boot ([^"]+)".*/\1/p' \
	"$version_header" | head -1)
if [[ -z "$UBOOT_VERSION" ]]; then
	echo "Could not extract U-Boot version from $version_header" >&2
	exit 1
fi
printf '%s\n' "$UBOOT_VERSION" > "$OUT_DIR/uboot-version.txt"

LK2ND_URL=$(lock_value LK2ND_URL)
LK2ND_COMMIT=$(lock_value LK2ND_COMMIT)
printf 'Cloning lk2nd at %s\n' "$LK2ND_COMMIT" | tee -a "$LOG"
run_logged git clone --filter=blob:none --no-checkout "$LK2ND_URL" "$LK2ND_SRC"
run_logged git -C "$LK2ND_SRC" fetch --depth=1 origin "$LK2ND_COMMIT"
run_logged git -C "$LK2ND_SRC" checkout --detach FETCH_HEAD
if [[ "$(git -C "$LK2ND_SRC" rev-parse HEAD)" != "$LK2ND_COMMIT" ]]; then
	echo "lk2nd checkout did not match sources.lock" >&2
	exit 1
fi
printf 'Building lk2nd-msm8953 (device DTB selection is from the pinned source)\n' | tee -a "$LOG"
run_logged make -C "$LK2ND_SRC" \
	"TOOLCHAIN_PREFIX=$LK2ND_TOOLCHAIN_PREFIX" \
	"LK2ND_ADTBS=../msm8952/sdm429-samsung-gtowifi.dtb" \
	lk2nd-msm8953
LK2ND_IMAGE="$LK2ND_SRC/build-lk2nd-msm8953/lk2nd.img"
if [[ ! -s "$LK2ND_IMAGE" ]]; then
	echo "lk2nd build did not produce $LK2ND_IMAGE" >&2
	exit 1
fi
cp "$LK2ND_IMAGE" "$OUT_DIR/lk2nd.img"

{
	printf 'UBOOT_REF=%s\nUBOOT_COMMIT=%s\n' "$UBOOT_REF" "$UBOOT_COMMIT"
	printf 'LK2ND_COMMIT=%s\n' "$LK2ND_COMMIT"
	printf 'UBOOT_VERSION=%s\n' "$UBOOT_VERSION"
	for key in GTOWIFI_LINEAGE_COMMIT GTOWIFI_KERNEL_COMMIT \
		MAINLINE_LINUX_COMMIT \
		LINEAGE_DEVICE_COMMIT LINEAGE_KERNEL_COMMIT MKBOOTIMG_COMMIT AVB_COMMIT; do
		printf '%s=%s\n' "$key" "$(lock_value "$key")"
	done
	for patch in "${patch_files[@]}"; do
		sha256sum "$patch"
	done
	sha256sum "$ROOT/patches/gtowifi/config.required"
} > "$OUT_DIR/build-provenance.txt"
cp "$LOCK" "$OUT_DIR/sources.lock"
echo "Build outputs written to $OUT_DIR"
