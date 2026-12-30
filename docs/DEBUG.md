# Debugging Target Hardware and Emulated Firmware

All three physical boards (**EK-RA8D2**, **FPB-RA8E1**, and **FPB-RA4T1**)
carry an on-board SEGGER J-Link OB, and emulated targets (including **RA8P1**)
debug directly through `ra8_emulator`.

## Debug Paths

- **SEGGER J-Link / Ozone (primary for silicon):** Day-to-day path across all
  physical boards and the path that programs MRAM. Configure `JLINK_DEVICE` /
  `JLINK_SN` in `.env` (`.env.example`) when targeting a specific board.
- **OpenOCD + `arm-none-eabi-gdb`:** GPL alternative requiring no vendor
  download. Attaches and debugs RAM-resident images (`load` into SRAM), using
  `scripts/dev/openocd/ek-ra8d2.cfg`.
- **`ra8-emulator` GDB RSP, DAP & CLI debugger:** Build the standalone CLI via
  `just apps::emulator::cli-canary` (or run single-app EIL via
  `just apps::emulator::only <app>`). The emulator exposes a built-in GDB
  remote stub (`ra8_emulator app.elf --gdb <port>`, each core as a GDB thread)
  and an interactive terminal debugger (`--debug`).

Hardware wrapper scripts live in `scripts/dev/` (`flash.sh`, `debug.sh`,
`ozone.sh`, `openocd_flash.sh`, `openocd_debug.sh`), exposed via
`just apps::hardware`. Editor launch configs live in [`IDE.md`](IDE.md).

## Gotchas

- **OpenOCD has no MRAM flash driver.** RA8D2 boots from MRAM at `0x02000000`
  and upstream OpenOCD has no RA MRAM driver; use SEGGER J-Link for persistent
  MRAM programming.
- **Cortex-M85 CPUID:** OpenOCD 0.12+ recognises M85; older builds attach but
  log `"Cortex-M unknown"`.
- **Secondary M33:** `ek-ra8d2.cfg` declares only the M85 target; debugging the
  M33 requires a second target declaration.
- **DAP / IDCODE:** OpenOCD target-ID values are compatibility settings, not a
  measured board identity check.
- **Linux USB permissions:** Install SEGGER udev rules (USB VID `1366`) for the
  on-board J-Link OB.

When in doubt during hardware bring-up, use the SEGGER path.
