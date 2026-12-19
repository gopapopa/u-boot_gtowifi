# Pinned patch input

`scripts/build.sh` applies patch files in this strict order:

1. `patches/dependencies/` — Luca Weiss's GDSC-flags v2 series (4 patches).
2. `patches/gt510/` — the required Android-boot prerequisites and Sam Day's
   QCDT, binman-config, and DTBH patches.
3. `patches/msm8917/` — optional reviewed adaptations only. The original
   preliminary MSM8917 v3 series is in `reference/`; only the sourced pinctrl
   integration at the directory top level is applied.
4. `patches/gtowifi/` — reviewed SDM429/gtowifi adaptations. The limited
   SDM439-compatible GCC provider and board DTS/binman/defconfig support are
   present. The handoff source paths are checked; runtime behavior still needs
   hardware.

The upstream mail messages are downloaded from the lore archive mirrors.
Their archive commit IDs and downloaded-file SHA-256 values are recorded in
`../sources.lock`; original mail headers, authors, and Message-IDs are
retained. The gt510 set includes only 01/13, 05/13, 06/13, 07/13, 08/13,
10/13, and 11/13: 01/13, 05/13, 06/13, and 08/13 are prerequisites required
for the requested QCDT/DTBH/binman configuration patches. Unrelated board
configurations from the series are excluded.

The MSM8917 v3 reference series modifies `arch/arm/mach-snapdragon/mem_map.c`,
which is absent from the pinned U-Boot `v2026.10` base. It is therefore stored
under `patches/msm8917/reference/` and must not be blindly applied. Only
reviewed, applicable patches placed at the top level of that directory are
applied. The top-level pinctrl integration is based on the exact compatible
used by the pinned gtowifi kernel DTS. A source-backed initial
`patches/gtowifi/config.required` and
`02-sdm429-board-support.patch` provide the target DTS, its source-backed
include graph, the QCDT binman overlay, the `lk2nd.pass-simplefb=xrgb8888`
image cmdline with a 32 bpp `x8r8g8b8` simple-framebuffer node, and
`configs/gtowifi_defconfig`, which enables `CONFIG_BUTTON_REMAP_PHONE_KEYS`
for the boot menu. The original board DTS is from the pinned
`yarons/linux_msm89x7` revision; only include paths are namespaced for U-Boot.
The config starts from upstream `qcom_defconfig`, disables upstream-DTS
selection, and selects the local tree. The pinned U-Boot/lk2nd build, image
packaging, and static verification pass. Runtime behavior still needs hardware
verification.
`git am --3way` conflicts are left visible and reported, never silently edited
or skipped.

Do not treat the MSM8917 series as an SDM429 register map. Keep SDM429-specific
addresses sourced from the pinned gtowifi DTS/kernel trees.
