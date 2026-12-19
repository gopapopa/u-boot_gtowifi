# U-Boot for Samsung Galaxy Tab A 8.0 (2019) Wi-Fi

Experimental build pipeline for the SM-T290 (`gtowifi`, SDM429). It prepares
U-Boot and lk2nd, packages an Android boot payload and the Samsung boot
partition layout, and verifies the result before an optional draft-first
GitHub prerelease.

The original GDSC dependency and the required gt510 binman patches (including
their prerequisites) are included and pinned. The original MSM8917 v3 series
is preserved as reference because its memory-map patch targets a source path
absent from the selected U-Boot base. A narrow, source-backed
SDM439-compatible GCC patch for gtowifi UART2 and SDCC clocks and a TLMM
driver matching the target's `qcom,msm8917-pinctrl` compatible are included
and compile. The board DTS and include graph come from the pinned gtowifi
Linux tree, with a QCDT binman overlay and a `qcom_defconfig`-derived target
defconfig. The Android boot image passes `lk2nd.pass-simplefb=xrgb8888` on its
header cmdline so lk2nd converts the active MDP5 splash pipe and buffer to
32 bpp; the DTS describes that buffer as `x8r8g8b8` with a 4-byte stride.
`CONFIG_BUTTON_REMAP_PHONE_KEYS=y` maps the phone volume and power keys to
menu keys. The pinned U-Boot/lk2nd build, image packaging, and static verifier
pass locally. Source review matches the lk2nd memory-handoff and simplefb
paths, but hardware boot, display output, and button input remain unverified.
No unverified SoC-wide hardware data is inferred.
See [TODO.md](TODO.md) and
[patches/README.md](patches/README.md).

## Build and verify

The workflow uses Ubuntu, U-Boot `v2026.10` by default, pinned lk2nd and
Android image-tool revisions, and the dependencies declared in
`.github/workflows/build-release.yml`. A manual workflow run can override
`uboot_ref`. For local builds, install the same packages/toolchains and run:

```sh
export UBOOT_REF=v2026.10
export UNPACK_BOOTIMG_PY=/path/to/unpack_bootimg.py
export AVBTOOL_PY=/path/to/avbtool.py
scripts/build.sh
export ARTIFACT_TAG=local-test
scripts/pack-images.sh
export GTOWIFI_SOURCE_DIR=/path/to/pinned/gtowifi_lineageos
scripts/verify.sh
scripts/release-notes.sh
```

`build.sh` applies top-level `.patch` files using `git am --3way` in this
order: dependencies, gt510, applicable MSM8917 adaptations, gtowifi. The
original MSM8917 series is nested under `patches/msm8917/reference/` and is
not applied unchanged. A conflict prints the remaining paths and exits without
resolving or skipping anything. Before building, it requires the generated
`configs/gtowifi_defconfig` and checks `patches/gtowifi/config.required`;
the board defconfig is supplied by `02-sdm429-board-support.patch`.
A fresh `BUILD_ROOT` is required; existing
build/source directories are never deleted or overwritten. The default
U-Boot ref is checked against its locked commit.
The U-Boot checkout keeps commit history (while filtering blobs) because
`git am --3way` needs the patch base objects to reconstruct merges.

The full-partition `boot.img` is the format checked by the upstream
`tools/check-boot-layout.py`: lk2nd starts at byte 0; `SEANDROIDENFORCE` and
the 512-byte `SignerVer02` block follow it; the U-Boot Android image starts at
512 KiB; the AVB footer is at the end of the 64 MiB partition. The separate
`boot-fastboot-v0.img` is the Android payload to pass to `fastboot boot` while
already in lk2nd. It is the Android image generated directly by U-Boot binman,
including QCDT, and is not wrapped a second time with `mkbootimg`. These are
separate because the source layout checker
requires the full-partition image to begin with lk2nd, whereas lk2nd's
`fastboot boot` consumes the Android payload. Do not assume one file can serve
both roles. `verify.sh` compares the fastboot payload to binman's output,
extracts it at 512 KiB, unpacks it, and checks that its kernel section matches
`u-boot.bin`.

First test only:

```sh
fastboot boot u-boot-gtowifi-<tag>-boot-fastboot-v0.img
```

Do **not** flash BOOT or RECOVERY until the boot handoff is confirmed on
hardware. Keep a recovery path through Samsung Download Mode using
Odin/heimdall. CI never communicates with or flashes a device.

## Image and release limitations

- The binman Android image uses header v0, page size 2048, base `0x80000000`,
  and kernel offset `0x8000`; the verifier checks its header, embedded kernel,
  QCDT v2 tuple, and embedded DTB identifiers. The raw AArch64 `u-boot.bin`
  is a separate build output.
- The Android boot image header carries `cmdline = "lk2nd.pass-simplefb=xrgb8888"`.
  lk2nd uses it to switch the preserved MDP5 pipe and framebuffer to 32 bpp
  before U-Boot starts; the matching simple-framebuffer node is `x8r8g8b8`
  with stride `800 * 4` and size `1280 * 800 * 4`.
- QCDT identifiers are sourced from lk2nd's gtowifi DTS:
  `QCOM_ID_SDM429` = 354 and `QCOM_BOARD_ID_MTP` = 8, both with variant 0.
- `boot-v2.img` is omitted because this pipeline does not build an lk2nd
  variant with `OSVERSION_IN_BOOTIMAGE=1`.
- `aboot.img` is omitted because no source-backed, verifiable SDM429
  `aboot.mbn`/hyp construction is available. If added later, it is for analysis
  only: stock Samsung aboot is signed, secure boot is expected to reject a
  replacement, and the image must never be flashed to gtowifi.
- No QEMU SDM429 model is known to this pipeline. Verification records the
  emulation step as `SKIP`, not as a successful boot.
- A release remains a prerelease until an SM-T290 boot has been confirmed.
  Release upload is draft-first; it is published only after every required
  asset uploads successfully. A tag-push release validates the already-pushed
  annotated tag; a manual release creates and pushes a new annotated tag only
  after checking that it does not exist.

## Sources, revisions, and licenses

All available sources, including archive commit IDs and SHA-256 values for
each downloaded patch, are pinned in [`sources.lock`](sources.lock).
`LineageOS/android_device_samsung_gtowifi` and
`android_kernel_samsung_sdm429` do not have a `lineage-23.2` branch; the
currently available `lineage-22.2` revisions are used only for cross-checks.

| Source | Pinned revision / use | License/provenance |
|---|---|---|
| U-Boot upstream | `v2026.10`, commit `5508406582f6f7120dce0c4b3059819a41788db2` | U-Boot, GPL-2.0-or-later |
| Sam Day, Android boot / gt510 patch series | archive commits in `sources.lock`; prerequisite patches 01/13, 05/13, 06/13, 08/13 plus QCDT 07/13, binman config 10/13, DTBH 11/13 | U-Boot contribution; original mail headers retained |
| Luca Weiss, GDSC flags v2 | archive commits in `sources.lock`; original 1/4–4/4 series | U-Boot contribution; original mail headers retained |
| Reza Kurniawan, preliminary MSM8917 v3 | archive commits in `sources.lock`; original 1/3–3/3 series | U-Boot contribution; reference only because patch 1/3 targets a path absent from the selected base |
| LineageOS lk2nd | `lineage-23.2`, `0cacc9443a9bdccd15a2ab4c4913fa57691e3453`; board IDs and lk2nd build | BSD-3-Clause |
| yarons/gtowifi_lineageos | `lineage-23.2`, `a6ba84c381cd838dde9e7f285e73f651d579ed69`; layout checker, image layout, boot-device data | Android/device files retain their source license; checker used as-is |
| yarons/linux_msm89x7 | `gtowifi/android-7.2.8-r21`, `bfc65082a3642a2f1448e942e573fea4f51518d9`; device DTS reference | DTS declares BSD-3-Clause |
| gtowifi board DTS support | `patches/gtowifi/02-sdm429-board-support.patch`; board DTS, SoC/PMIC/QDSP6 include graph and bindings, U-Boot overlay with the 32 bpp display cmdline, and defconfig with phone-key remapping; source paths and SHA-256 values in `sources.lock` | Original per-file SPDX identifiers retained |
| Linux mainline GCC | commit `01501348095533e86c662735e2b45e32950f77a6`; `gcc-sdm439` descriptor and shared UART/SDCC clock data | GPL-2.0-only; source files and SHA-256 values pinned in `sources.lock` |
| gtowifi GCC adapter | `patches/gtowifi/01-sdm439-gcc-clocks.patch`; only UART2 and SDCC1/2 subset | GPL-2.0-only; derived clock data and source commit are documented in the patch |
| gtowifi TLMM adapter | `patches/msm8917/01-msm8917-pinctrl.patch`; exact target-DTS compatible and matching target-kernel pinctrl source | U-Boot contribution based on Reza Kurniawan's pinned patch; GPL-2.0-only |
| LineageOS gtowifi device/kernel | `lineage-22.2`, commits in `sources.lock`; corroboration only | Preserve per-file upstream licenses |
| LineageOS mkbootimg / AVB | commits `808ecd09666ffe0ff5800f02af693abce56eb395` / `01ecfc9c3df4fbe3e785185742f3313252e70a18` | Apache-2.0 |
| msm8916-mainline `gen-uboot-img` | commit `6264275391df0e4952dab7a9c663ebfa21541302`; packaging reference only | Preserve source license |
| msm8916-mainline `qhypstub` | commit `fca3c513b6fb5e5b8fabae21dac1f4a5c0b51bc6`; **not applied** | Not validated for SDM429; EL remains an open risk |

The pinned gtowifi kernel DTS files and their SHA-256 values are also recorded
in `sources.lock`. `gtowifi_defconfig` derives from upstream `qcom_defconfig`,
turns off upstream-DTS selection, selects the local board tree, and enables
the target-compatible pinctrl and GCC drivers. In the source DTS,
`sdm429.dtsi` includes `sdm439.dtsi`, which declares the GCC as
`qcom,gcc-sdm439`; this supports the driver's exact compatible match, not a
general claim that SDM429 and SDM439 are identical.

Authors and projects retain copyright and license in upstream contributions.
Any supplied patch must keep its original author, commit message, and license
metadata. Do not merge sources with incompatible terms without review.

## Outstanding blockers and hardware-only checks

See [TODO.md](TODO.md). U-Boot and the target DTB compile, and the complete
image verifier passes. Source review matches the lk2nd memory-handoff and
simplefb code paths, but successful runtime memory discovery and the
lk2nd-to-U-Boot handoff are not established on hardware.
Physical-device verification remains required before any release is treated
as bootable.

Only a physical device can establish: successful handoff from Samsung
bootloader through lk2nd to U-Boot; correct DTB selection, memory sizing, and
peripheral initialization; display output and button input; the actual
signer/footer acceptance of the combined image; EL1/EL2 entry behavior; and
recovery behavior. Do not infer these from a build or QEMU skip.
