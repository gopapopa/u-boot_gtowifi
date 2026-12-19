# Open TODOs

- [ ] Confirm the actual SM-T290/lk2nd handoff FDT and memory sizing on hardware.
  The imported Linux DTS has a zero-sized `/memory/reg` for bootloader
  population. Source review shows lk2nd fills `/memory` from SMEM SDRAM
  entries and U-Boot can fall back to that external handoff FDT, but this path
  is not confirmed on gtowifi. Do not guess RAM size or reserved-memory data.
- [ ] Validate the limited GCC and MSM8917-compatible pinctrl driver behavior
  on hardware; compiling these source-backed subsets does not establish
  SDM429-wide register compatibility.
- [ ] Test lk2nd + U-Boot boot handoff, DTB selection, and signing behavior on
  an SM-T290; determine whether the handoff enters EL1 or EL2.
- [ ] Test the 32 bpp display handoff on an SM-T290: `lk2nd.pass-simplefb=xrgb8888`
  with the `x8r8g8b8` simple-framebuffer console. Confirm that volume up,
  volume down, and power act as menu keys.
- [ ] Consider an `aboot.img` only if a source-backed, verifiable construction
  becomes available; never flash it to gtowifi.
