# gtowifi adaptation status

`01-sdm439-gcc-clocks.patch` adds a deliberately small GCC provider for
BLSP1 UART2 and SDCC1/SDCC2. The pinned target kernel source has
`sdm429.dtsi` include `sdm439.dtsi`, which describes the inherited GCC as
`qcom,gcc-sdm439`. This justifies matching that exact compatible; it does not
establish that SDM429 and SDM439 are interchangeable SoCs.

The clock rates and GCC offsets come from Linux mainline commit
`01501348095533e86c662735e2b45e32950f77a6`, file
`drivers/clk/qcom/gcc-msm8917.c`; the binding IDs come from the corresponding
`qcom,gcc-msm8917.h`. Both paths and source hashes are in `sources.lock`.
Only UART2 and the SDCC1/2 interface/core gates and rates are implemented.
The SDCC1 table intentionally omits GPLL4-based 192/384 MHz entries: U-Boot
requests 201.5 MHz, and its `qcom_find_freq()` selects the fastest table entry
when the request is above the maximum. The implemented cap therefore returns
200 MHz rather than selecting 384 MHz. This cap is a conservative software
choice, not a hardware-tested operating point.

The driver does not implement other GCC clocks, resets, GDSCs, or parent-PLL
initialization. UART/MMC runtime operation and whether firmware leaves required
parents enabled remain unverified. The vendor `clock-gcc-8953.c` has only
`qcom,gcc-8953` and `qcom,gcc-sdm632` compatibles and is not used.

Other source-backed target facts:

- TLMM is `qcom,msm8917-pinctrl` at `0x01000000` (size `0x300000`). The
  target kernel's pinned `pinctrl-msm8917.c` declares the exact compatible,
  134 GPIOs, and `0x1000` register stride. The driver integration is in
  `patches/msm8917/01-msm8917-pinctrl.patch` and compiles; muxing and GPIO
  behavior still need hardware validation.
- BLSP1 UART2 is `qcom,msm-uartdm-v1.4` at `0x078b0000`.
- eMMC and SDHC are `qcom,sdhci-msm-v4` at `0x07824900` and `0x07864900`.
- The inherited `memory@80000000` node has a zero-sized `reg` for the
  bootloader to populate. The pinned lk2nd source fills `/memory` from SMEM
  SDRAM entries in its external handoff FDT; U-Boot uses that FDT when its
  internal `/memory` has no valid range.

`02-sdm429-board-support.patch` imports the exact target board DTS and SoC /
PMIC / QDSP6 include graph from the pinned kernel commit. It keeps the original
SPDX headers and records each source path and SHA-256 in `sources.lock`.
The board DTS only changes include paths to namespace copied files under
`gtowifi/` and adds the source-pinned RPM power-domain binding needed by the
SDM439 include. The QCDT IDs are 354 and 8 from lk2nd, each with variant 0.

The `sdm429-samsung-gtowifi-u-boot.dtsi` overlay sets
`cmdline = "lk2nd.pass-simplefb=xrgb8888"` on the binman Android boot image.
U-Boot v2026.10 has no 24 bpp framebuffer format, so this asks lk2nd's
cont-splash path to convert the active MDP5 pipe and buffer to 32 bpp before
U-Boot starts. The DTS `chosen/framebuffer0` node describes that buffer as
`x8r8g8b8` with size `1280 * 800 * 4` and stride `800 * 4`.
`CONFIG_BUTTON_REMAP_PHONE_KEYS=y` maps `KEY_VOLUMEUP` to `KEY_UP`,
`KEY_VOLUMEDOWN` to `KEY_DOWN`, and `KEY_POWER` to `KEY_ENTER` for the boot
menu. Display output and button behavior are not yet tested on hardware.

`configs/gtowifi_defconfig` is derived from the pinned U-Boot `qcom_defconfig`;
it disables `OF_UPSTREAM`, selects the local `sdm429-samsung-gtowifi` tree, and
enables the target GCC, UART, MMC, and MSM8917-compatible pinctrl drivers.
The `u-boot.dtsi` overlay asks binman to create a header-v0 Android image with
page size 2048, base `0x80000000`, and QCDT. Binman emits this as
`u-boot-gtowifi-android.img`; it is the fastboot payload and must not be wrapped
in a second Android header.

The target kernel DTS intentionally gives `/memory` a zero-sized range for
the bootloader to populate. Source review of the pinned lk2nd tree shows that
lk2nd fills `/memory` from SMEM SDRAM entries and passes its FDT to U-Boot,
which saves it and falls back to it when its internal `/memory` has no valid
range. This path matches the pinned sources but has not been confirmed on an
SM-T290. Do not invent a RAM size or claim this build is bootable until that
handoff is established. The complete U-Boot/lk2nd build, binman image, and
static verification pass; runtime behavior remains unverified.

The initial `config.required` checks the board architecture, the UART, MMC,
pinctrl, and GCC drivers, and phone-key remapping using the generated
`.config`.
The original MSM8917 reserved-memory patch targets a path absent from this
U-Boot base. Do not claim functional UART/MMC/GPIO or infer SDM429-wide
register compatibility from the implemented driver subsets.
