# Debugging Target Hardware and Emulated Firmware

All three physical boards (**EK-RA8D2**, **FPB-RA8E1**, and **FPB-RA4T1**)
carry an on-board SEGGER J-Link OB, and emulated targets (including **RA8P1**)
can be debugged directly through `ra8_emulator`.

**SEGGER J-Link / Ozone.** Proprietary, free for evaluation, with a polished GUI
debugger. This is what the project develops against day to day across all
physical boards (set `JLINK_DEVICE` / `JLINK_SN` in `.env` when targeting a
specific board), and it is the path that can program MRAM.

**OpenOCD + arm-none-eabi-gdb.** GPL, and needs no vendor download -- which is
the whole point if you cannot install the SEGGER package. It attaches and
debugs, but read the MRAM limitation below before relying on it to flash.

**ra8-emulator GDB RSP & browser workbench.** `tools/ra8_emulator` exposes a
built-in GDB remote stub (`ra8_emulator app.elf --gdb <port>`, with each core as
a thread), an interactive terminal debugger (`--debug`), and the Angular browser
workbench (`just apps::emulator::serve`).

Wrapper scripts for physical hardware live in `scripts/dev/` (`flash.sh`,
`debug.sh`, and `ozone.sh` for SEGGER; `openocd_flash.sh` and
`openocd_debug.sh` for OpenOCD), wrapped by `just apps::hardware`. The checked-in
OpenOCD board config is `scripts/dev/openocd/ek-ra8d2.cfg`, which targets
EK-RA8D2 and documents its limits inline.

## Gotchas

- **OpenOCD has no MRAM flash driver.** The RA8D2 boots from MRAM at
  `0x02000000`, and there is no upstream OpenOCD driver for the RA-series MRAM
  controller. RAM-resident loads work today, including `load` from gdb into
  SRAM, but persistent MRAM programming falls back to the SEGGER path. This is
  the one reason the two paths are not interchangeable.
- **Cortex-M85 CPUID.** OpenOCD recognises the M85 from 0.12 onward. An older
  build still attaches, but logs "Cortex-M unknown" -- easy to misread as a
  broken connection.
- **The secondary M33 is not configured.** The board config declares only the
  M85 target. Debugging the M33 requires a second target declaration.
- **DAP / IDCODE validation is not part of the OpenOCD configuration.** Treat
  its target-identification settings as compatibility values, not evidence of
  a measured board identity.
- **Linux needs libusb permissions** for the on-board probe. The SEGGER udev
  rules cover it, or add a generic rule for SEGGER's USB vendor ID `1366`.

When in doubt during hardware bring-up, use the SEGGER path.
