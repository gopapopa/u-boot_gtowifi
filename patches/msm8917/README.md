# Preliminary MSM8917 v3 reference series

The original `[PATCH v3 0/3] Add preliminary support for MSM8917` series by
Reza Kurniawan (2026-09-16) is retained under `reference/`:

1. `reference/01-reserved-memory.patch`
2. `reference/02-msm8917-gcc.patch`
3. `reference/03-msm8917-pinctrl.patch`

Patch 1/3 targets `arch/arm/mach-snapdragon/mem_map.c`, which is absent from
the pinned U-Boot `v2026.10` base, so the complete series cannot be applied
unchanged. Patch 2/3 GCC is retained as reference only; using its full
MSM8917-wide clock map for SDM429 is not justified. Patch 3/3 pinctrl is
integrated as `01-msm8917-pinctrl.patch`: the target kernel DTS declares the
exact `qcom,msm8917-pinctrl` compatible, and its matching source confirms the
GPIO count and register stride. The U-Boot object compiles, but hardware
mux/GPIO behavior remains untested.

The pinned gtowifi DTS declares `qcom,msm8917-pinctrl`, and the target kernel
confirms the `0x1000` GPIO register stride. Linux mainline commit
`01501348095533e86c662735e2b45e32950f77a6` has an explicit `qcom,gcc-sdm439`
descriptor. It reuses the MSM8937 clock table and applies SDM439-specific
overrides to multimedia/GPU clocks; the separate, limited UART2/SDCC clock
adapter is in `../gtowifi/01-sdm439-gcc-clocks.patch`. Neither that adapter nor
the pinctrl integration establishes general SDM429/MSM8917 hardware identity.
Relevant file hashes and source commits are pinned in `../../sources.lock`.
