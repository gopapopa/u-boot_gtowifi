# Open TODOs

- [ ] Inspect the actual SM-T290/lk2nd handoff FDT and establish memory sizing.
  The imported Linux DTS has a zero-sized `/memory/reg` for bootloader
  population; U-Boot can fall back to an external handoff FDT, but this path
  is not confirmed on gtowifi. Do not guess RAM size or reserved-memory data.
- [ ] Validate the limited GCC and MSM8917-compatible pinctrl driver behavior
  on hardware; compiling these source-backed subsets does not establish
  SDM429-wide register compatibility.
- [ ] Test lk2nd + U-Boot boot handoff, DTB selection, and signing behavior on
  an SM-T290; determine whether the handoff enters EL1 or EL2.
- [ ] Consider an `aboot.img` only if a source-backed, verifiable construction
  becomes available; never flash it to gtowifi.
