#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
OUT_DIR=${OUT_DIR:-"$ROOT/out"}
ARTIFACT_DIR=${ARTIFACT_DIR:-"$OUT_DIR/artifacts"}
ARTIFACT_TAG=${ARTIFACT_TAG:-dev}
PARTITION_SIZE=${PARTITION_SIZE:-67108864}
LK2ND_OFFSET=${LK2ND_OFFSET:-524288}
BASE=${BASE:-0x80000000}
KERNEL_OFFSET=${KERNEL_OFFSET:-0x00008000}
MSM_ID=${GTOWIFI_QCOM_MSM_ID:-354}
BOARD_ID=${GTOWIFI_QCOM_BOARD_ID:-8}
REPORT="$OUT_DIR/verify-report.txt"
PREFIX="$ARTIFACT_DIR/u-boot-gtowifi-$ARTIFACT_TAG"
FAILURES=0
VERIFY_TMP=$(mktemp -d)
trap 'rm -rf "$VERIFY_TMP"' EXIT

mkdir -p "$OUT_DIR" "$ARTIFACT_DIR"
: > "$REPORT"
record() {
	local status=$1 message=$2
	printf '%-5s %s\n' "$status" "$message" | tee -a "$REPORT"
	[[ "$status" != FAIL ]] || FAILURES=$((FAILURES + 1))
}
file_nonempty() { [[ -s "$1" ]]; }

check_dtb_ids() {
	local dtb_path=$1 label=$2 dts_path
	dts_path=$(mktemp "$VERIFY_TMP/dtb.XXXXXX")
	if ! dtc -I dtb -O dts "$dtb_path" > "$dts_path" 2>> "$REPORT"; then
		record FAIL "$label could not be parsed by dtc"
		rm -f "$dts_path"
		return
	fi
	if python3 - "$dts_path" "$MSM_ID" "$BOARD_ID" <<'PY' 2>&1 | tee -a "$REPORT"
import re
import sys

text = open(sys.argv[1]).read()
expected_msm, expected_board = map(int, sys.argv[2:])

def cells(prop):
    match = re.search(r"\b" + re.escape(prop) + r"\s*=\s*<([^>]+)>;", text)
    if not match:
        return []
    return [int(value, 0) for value in re.findall(r"0x[0-9a-fA-F]+|[0-9]+", match.group(1))]

msm = cells("qcom,msm-id")
board = cells("qcom,board-id")
checks = [
    (len(msm) >= 2 and msm[0] == expected_msm and msm[1] == 0,
     f"qcom,msm-id={msm}, expected [{expected_msm}, 0]"),
    (len(board) >= 2 and board[0] == expected_board and board[1] == 0,
     f"qcom,board-id={board}, expected [{expected_board}, 0]"),
]
for ok, message in checks:
    print(("PASS: " if ok else "FAIL: ") + message)
if not all(ok for ok, _ in checks):
    raise SystemExit(1)
PY
	then
		record PASS "$label contains the lk2nd gtowifi identifiers"
	else
		record FAIL "$label qcom,msm-id or qcom,board-id mismatch"
	fi
	if strings "$dtb_path" | grep -Eiq 'TODO|FIXME|DEADBEEF|PLACEHOLDER'; then
		record FAIL "TODO/FIXME placeholder string found in $label"
	else
		record PASS "no TODO/FIXME placeholder strings in $label"
	fi
	rm -f "$dts_path"
}

required=(
	"$OUT_DIR/u-boot.bin"
	"$OUT_DIR/u-boot.dtb"
	"$OUT_DIR/u-boot"
	"$OUT_DIR/u-boot-gtowifi-android.img"
	"$OUT_DIR/.config"
	"$OUT_DIR/build.log"
	"$OUT_DIR/lk2nd.img"
	"$PREFIX-boot.img"
	"$PREFIX-boot-fastboot-v0.img"
	"$PREFIX-u-boot.bin"
	"$PREFIX-u-boot.dtb"
	"$PREFIX-u-boot.elf"
	"$PREFIX-u-boot.config"
	"$PREFIX-build.log"
	"$PREFIX-build-provenance.txt"
	"$PREFIX-packaging-notes.txt"
)
for file in "${required[@]}"; do
	if file_nonempty "$file"; then
		record PASS "non-empty: ${file#"$ROOT/"}"
	else
		record FAIL "missing or empty: ${file#"$ROOT/"}"
	fi
done

if [[ -s "$OUT_DIR/u-boot" ]]; then
	if file "$OUT_DIR/u-boot" | grep -Eqi 'ARM aarch64|AArch64'; then
		record PASS "ELF reports AArch64: file"
	else
		record FAIL "ELF is not identified as AArch64 by file"
	fi
	if aarch64-linux-gnu-objdump -f "$OUT_DIR/u-boot" 2>&1 | grep -qi 'architecture: aarch64'; then
		record PASS "ELF architecture is aarch64-linux-gnu-objdump"
	else
		record FAIL "objdump did not identify an AArch64 ELF"
	fi
fi

LAYOUT_CHECKER=${GTOWIFI_LAYOUT_CHECKER:-${GTOWIFI_SOURCE_DIR:-}/tools/check-boot-layout.py}
if [[ -s "$PREFIX-boot.img" && -f "$LAYOUT_CHECKER" ]]; then
	if python3 "$LAYOUT_CHECKER" "$PREFIX-boot.img" \
		--offset "$LK2ND_OFFSET" --partition-size "$PARTITION_SIZE" \
		2>&1 | tee -a "$REPORT"; then
		record PASS "pinned gtowifi check-boot-layout.py"
	else
		record FAIL "pinned gtowifi check-boot-layout.py"
	fi
else
	record FAIL "missing boot image or tools/check-boot-layout.py from pinned gtowifi source"
fi

if [[ -s "$PREFIX-boot.img" && -s "$PREFIX-boot-fastboot-v0.img" ]]; then
	payload_size=$(stat -c %s "$PREFIX-boot-fastboot-v0.img")
	embedded_payload="$VERIFY_TMP/embedded-payload.img"
	if cmp -s "$PREFIX-boot-fastboot-v0.img" "$OUT_DIR/u-boot-gtowifi-android.img"; then
		record PASS "fastboot image is the unmodified binman Android image"
	else
		record FAIL "fastboot image differs from the binman Android image"
	fi
	if dd if="$PREFIX-boot.img" of="$embedded_payload" iflag=skip_bytes,count_bytes \
		skip="$LK2ND_OFFSET" count="$payload_size" status=none &&
		cmp -s "$embedded_payload" "$PREFIX-boot-fastboot-v0.img"; then
		record PASS "Android payload at ${LK2ND_OFFSET}-byte offset matches fastboot image"
		payload="$embedded_payload"
	else
		record FAIL "Android payload at ${LK2ND_OFFSET}-byte offset does not match fastboot image"
		payload=""
	fi
else
	payload=""
fi

if [[ -n "$payload" && -s "$payload" ]]; then
	if python3 - "$payload" "$BASE" "$KERNEL_OFFSET" <<'PY' 2>&1 | tee -a "$REPORT"
import struct
import sys

path, base_arg, offset_arg = sys.argv[1:]
expected_base = int(base_arg, 0)
kernel_offset = int(offset_arg, 0)
data = open(path, "rb").read()
if data[:8] != b"ANDROID!":
    raise SystemExit("FAIL: missing ANDROID! magic")
kernel_size, kernel_addr, _, _, _, _, _, page_size = struct.unpack_from("<8I", data, 8)
dt_size_or_version = struct.unpack_from("<I", data, 40)[0]
header_version = 0 if dt_size_or_version > 4 else dt_size_or_version
actual_base = kernel_addr - kernel_offset
checks = [
    (header_version == 0, f"header version is {header_version}"),
    (page_size == 2048, f"page size is {page_size}"),
    (actual_base == expected_base, f"base inferred from kernel address is 0x{actual_base:x}"),
    (kernel_addr == expected_base + kernel_offset,
     f"kernel address is 0x{kernel_addr:x} (expected 0x{expected_base + kernel_offset:x})"),
    (kernel_size > 0, f"kernel section size is {kernel_size}"),
]
for ok, message in checks:
    print(("PASS: " if ok else "FAIL: ") + message)
if not all(ok for ok, _ in checks):
    raise SystemExit(1)
PY
	then
		record PASS "Android boot header magic/version/page-size/base/kernel_addr"
	else
		record FAIL "Android boot header magic/version/page-size/base/kernel_addr"
	fi

	if [[ -n "${UNPACK_BOOTIMG_PY:-}" && -s "$UNPACK_BOOTIMG_PY" ]]; then
		unpack_dir=$(mktemp -d)
		unpack_input="$VERIFY_TMP/unpack-input.img"
		cp "$payload" "$unpack_input"
		python3 - "$unpack_input" <<'PY'
import struct
import sys

with open(sys.argv[1], "r+b") as image:
    image.seek(40)
    dt_size = struct.unpack("<I", image.read(4))[0]
    if dt_size > 4:
        # QCDT v0 uses this legacy field for dt_size, not header_version.
        image.seek(40)
        image.write(bytes(4))
PY
		if python3 "$UNPACK_BOOTIMG_PY" --boot_img "$unpack_input" --out "$unpack_dir" \
			>> "$REPORT" 2>&1 && [[ -s "$unpack_dir/kernel" ]] &&
			cmp -s "$unpack_dir/kernel" "$OUT_DIR/u-boot.bin"; then
			record PASS "unpacked kernel section is byte-identical to u-boot.bin"
		else
			record FAIL "unpack_bootimg kernel section does not match u-boot.bin"
		fi
		rm -rf "$unpack_dir"
	else
		record FAIL "pinned unpack_bootimg.py is unavailable"
	fi

	qcdt_dtb="$VERIFY_TMP/qcdt.dtb"
	if python3 - "$payload" "$qcdt_dtb" "$MSM_ID" "$BOARD_ID" <<'PY' 2>&1 | tee -a "$REPORT"
import struct
import sys

image_path, dtb_path = sys.argv[1:3]
expected_msm, expected_board = map(int, sys.argv[3:])
data = open(image_path, "rb").read()
if data[:8] != b"ANDROID!":
    raise SystemExit("FAIL: missing Android boot magic")
page_size = struct.unpack_from("<I", data, 36)[0]
dt_size = struct.unpack_from("<I", data, 40)[0]
qcdt_offset = data.find(b"QCDT")
if qcdt_offset < 0:
    raise SystemExit("FAIL: QCDT marker is absent")
magic, version, count = struct.unpack_from("<4sII", data, qcdt_offset)
platform, variant, subtype, soc_rev, dtb_offset, dtb_size = \
    struct.unpack_from("<6I", data, qcdt_offset + 12)
checks = [
    (magic == b"QCDT", f"QCDT magic is {magic!r}"),
    (version == 2, f"QCDT version is {version}"),
    (count == 1, f"QCDT entry count is {count}"),
    (dt_size > 4 and qcdt_offset + dt_size <= len(data),
     f"QCDT table size {dt_size} fits the Android image"),
    (platform == expected_msm and variant == expected_board and
     subtype == 0 and soc_rev == 0,
     f"QCDT tuple is [{platform}, {variant}, {subtype}, {soc_rev}], "
     f"expected [{expected_msm}, {expected_board}, 0, 0]"),
    (page_size > 0 and dtb_offset % page_size == 0 and dtb_size > 0 and
     dtb_offset + dtb_size <= dt_size,
     f"QCDT DTB offset/size is {dtb_offset}/{dtb_size}"),
]
dtb_start = qcdt_offset + dtb_offset
if dtb_start + 8 <= len(data) and data[dtb_start:dtb_start + 4] == b"\xd0\x0d\xfe\xed":
    fdt_size = struct.unpack_from(">I", data, dtb_start + 4)[0]
    checks.append((40 <= fdt_size <= dtb_size,
                   f"embedded FDT size is {fdt_size} bytes"))
else:
    fdt_size = 0
    checks.append((False, "QCDT entry does not begin with an FDT"))
for ok, message in checks:
    print(("PASS: " if ok else "FAIL: ") + message)
if not all(ok for ok, _ in checks):
    raise SystemExit(1)
with open(dtb_path, "wb") as dtb:
    dtb.write(data[dtb_start:dtb_start + fdt_size])
PY
	then
		record PASS "QCDT v2 table contains the expected SoC/board tuple and FDT"
	else
		record FAIL "QCDT table or embedded FDT is invalid"
	fi
fi

if [[ -s "$OUT_DIR/u-boot.dtb" ]]; then
	check_dtb_ids "$OUT_DIR/u-boot.dtb" "control DTB"
fi
if [[ -s "${qcdt_dtb:-}" ]]; then
	check_dtb_ids "$qcdt_dtb" "QCDT DTB"
fi

CONFIG_REQUIRED="$ROOT/patches/gtowifi/config.required"
if [[ ! -s "$CONFIG_REQUIRED" ]]; then
	record FAIL "patches/gtowifi/config.required is missing"
elif grep -Eqi 'TODO|FIXME' "$CONFIG_REQUIRED"; then
	record FAIL "config.required still contains a TODO/FIXME placeholder"
else
	config_ok=1
	while IFS= read -r option || [[ -n "$option" ]]; do
		[[ -z "$option" || "$option" == \#* ]] && continue
		if [[ ! "$option" =~ ^CONFIG_[A-Za-z0-9_]+=(y|m|n|\"[^\"]*\"|[0-9]+)$ ]]; then
			record FAIL "invalid expected config entry: $option"
			config_ok=0
			continue
		fi
		if ! grep -Fxq "$option" "$OUT_DIR/.config"; then
			record FAIL "missing expected config: $option"
			config_ok=0
		fi
	done < "$CONFIG_REQUIRED"
	((config_ok == 0)) || record PASS "all expected CONFIG options are present"
fi

mapfile -t gtowifi_patches < <(find "$ROOT/patches/gtowifi" -maxdepth 1 -type f -name '*.patch' -print)
if ((${#gtowifi_patches[@]})) &&
	grep -nEi 'TODO|FIXME|DEADBEEF|PLACEHOLDER' "${gtowifi_patches[@]}" > "$OUT_DIR/todo-scan.txt"; then
	record FAIL "TODO/FIXME placeholder detected in gtowifi patches"
else
	record PASS "no TODO/FIXME placeholder in gtowifi patch sources"
fi

if [[ -s "$PREFIX-boot.img" ]] && (( $(stat -c %s "$PREFIX-boot.img") == PARTITION_SIZE )); then
	record PASS "full boot image size matches partition size ${PARTITION_SIZE}"
elif [[ -e "$PREFIX-boot.img" ]]; then
	record FAIL "full boot image does not match partition size ${PARTITION_SIZE}"
fi

if command -v qemu-system-aarch64 >/dev/null 2>&1 &&
	qemu-system-aarch64 -machine help 2>/dev/null | grep -qi 'sdm429'; then
	record SKIP "QEMU lists an SDM429 model, but no validated boot invocation is configured"
else
	record SKIP "no QEMU SDM429 machine model is available; no emulation success is claimed"
fi

sha_file="$PREFIX-SHA256SUMS"
write_checksums() {
	(
		cd "$ARTIFACT_DIR"
		find . -maxdepth 1 -type f ! -name '*-SHA256SUMS' -printf '%f\n' |
			sort | while IFS= read -r artifact; do
				sha256sum "$artifact"
			done
	) > "$sha_file"
}

cp "$REPORT" "$PREFIX-verify-report.txt"
write_checksums
if [[ -s "$sha_file" ]] &&
	(cd "$ARTIFACT_DIR" && sha256sum --check "$(basename "$sha_file")" >/dev/null); then
	record PASS "SHA256SUMS generated and validated"
else
	record FAIL "SHA256SUMS is empty or does not validate"
fi

printf '\n%s\n' "$([[ "$FAILURES" == 0 ]] && echo 'RESULT: PASS' || echo 'RESULT: FAIL')" | tee -a "$REPORT"
cp "$REPORT" "$PREFIX-verify-report.txt"
write_checksums
cp "$sha_file" "$OUT_DIR/SHA256SUMS"
if ! (cd "$ARTIFACT_DIR" && sha256sum --check "$(basename "$sha_file")" >/dev/null); then
	record FAIL "final SHA256SUMS validation"
	sed -i 's/^RESULT: PASS$/RESULT: FAIL/' "$REPORT"
	cp "$REPORT" "$PREFIX-verify-report.txt"
	write_checksums
	cp "$sha_file" "$OUT_DIR/SHA256SUMS"
	exit 1
fi

if ((FAILURES)); then
	exit 1
fi
