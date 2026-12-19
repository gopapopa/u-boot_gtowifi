#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
OUT_DIR=${OUT_DIR:-"$ROOT/out"}
ARTIFACT_DIR=${ARTIFACT_DIR:-"$OUT_DIR/artifacts"}
LK2ND_IMG=${LK2ND_IMG:-"$OUT_DIR/lk2nd.img"}
ARTIFACT_TAG=${ARTIFACT_TAG:-dev}
PARTITION_SIZE=${PARTITION_SIZE:-67108864}
LK2ND_OFFSET=${LK2ND_OFFSET:-524288}
AVB_FOOTER_RESERVE=${AVB_FOOTER_RESERVE:-69632}

if [[ ! "$ARTIFACT_TAG" =~ ^[A-Za-z0-9._-]+$ ]]; then
	echo "ARTIFACT_TAG contains unsupported characters: $ARTIFACT_TAG" >&2
	exit 1
fi

for file in "$OUT_DIR/u-boot.bin" "$OUT_DIR/u-boot.dtb" "$OUT_DIR/u-boot" \
	"$OUT_DIR/u-boot-gtowifi-android.img" \
	"$OUT_DIR/.config" "$OUT_DIR/build.log" "$OUT_DIR/build-provenance.txt" "$LK2ND_IMG"; do
	if [[ ! -s "$file" ]]; then
		echo "Required build output missing or empty: $file" >&2
		exit 1
	fi
done

if [[ -n "${AVBTOOL_PY:-}" ]]; then
	avbtool=(python3 "$AVBTOOL_PY")
elif command -v avbtool >/dev/null 2>&1; then
	avbtool=(avbtool)
else
	echo "avbtool is required (set AVBTOOL_PY)." >&2
	exit 1
fi

mkdir -p "$ARTIFACT_DIR"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

payload="$tmp/boot-fastboot-v0.img"
cp "$OUT_DIR/u-boot-gtowifi-android.img" "$payload"

chain="$tmp/boot.img"
cp "$LK2ND_IMG" "$chain"
printf 'SignerVer02' >> "$chain"
truncate -s +501 "$chain"
if (( $(stat -c %s "$chain") > LK2ND_OFFSET )); then
	echo "lk2nd and its 512-byte SignerVer02 block exceed ${LK2ND_OFFSET} bytes" >&2
	exit 1
fi
truncate -s "$LK2ND_OFFSET" "$chain"
cat "$payload" >> "$chain"
if (( $(stat -c %s "$chain") > PARTITION_SIZE - AVB_FOOTER_RESERVE )); then
	echo "Android boot payload leaves too little room for the AVB footer" >&2
	exit 1
fi
"${avbtool[@]}" add_hash_footer \
	--image "$chain" \
	--partition_size "$PARTITION_SIZE" \
	--partition_name boot \
	--algorithm NONE
if (( $(stat -c %s "$chain") != PARTITION_SIZE )); then
	echo "AVB tool did not produce the configured ${PARTITION_SIZE}-byte partition image" >&2
	exit 1
fi

prefix="$ARTIFACT_DIR/u-boot-gtowifi-$ARTIFACT_TAG"
cp "$chain" "$prefix-boot.img"
cp "$payload" "$prefix-boot-fastboot-v0.img"
cp "$OUT_DIR/u-boot.bin" "$prefix-u-boot.bin"
cp "$OUT_DIR/u-boot.dtb" "$prefix-u-boot.dtb"
cp "$OUT_DIR/u-boot" "$prefix-u-boot.elf"
cp "$OUT_DIR/.config" "$prefix-u-boot.config"
cp "$OUT_DIR/build.log" "$prefix-build.log"
cp "$OUT_DIR/build-provenance.txt" "$prefix-build-provenance.txt"
printf '%s\n' \
	'aboot.img: not generated; no verified SDM429 aboot.mbn/hyp construction is available.' \
	'boot-v2.img: not generated; the required OSVERSION_IN_BOOTIMAGE=1 lk2nd variant is not built.' \
	> "$OUT_DIR/packaging-notes.txt"
cp "$OUT_DIR/packaging-notes.txt" "$prefix-packaging-notes.txt"
echo "Images and versioned build artifacts written to $ARTIFACT_DIR"
