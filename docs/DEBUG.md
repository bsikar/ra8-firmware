# Debugging Target Hardware and Emulated Firmware

All three physical boards (**EK-RA8D2**, **FPB-RA8E1**, and **FPB-RA4T1**)
carry an on-board SEGGER J-Link OB and also accept external CMSIS-DAP probes.
Physical flashing, RTT scraping, memory probing, and GDB debugging default to
[`ra8_probe`](https://github.com/bsikar/ra8-probe) (`v0.1.5`), while emulated targets
(including **RA8P1**) debug directly through `ra8_emulator`.

## Debug Paths

- **`ra8_probe` (primary default for silicon):** Native SWD debugger,
  MRAM/FACI flash programmer, non-halting RTT tool, and multi-core GDB RSP
  server (`127.0.0.1:2331`) supporting J-Link OB USB and CMSIS-DAP probes with
  zero SEGGER runtime binaries. Enforces the Option-Setting / GP-OTP / ARC /
  DLM safety fence by default before every non-volatile write. Configure
  `RA8_PROBE_BIN`, `RA8_PROBE_SERIAL`, and `RA8_TARGET` in `.env`
  (`.env.example`) when pinning a probe or target (`ra8_probe list`,
  `ra8_probe targets`, `ra8_probe flash`, `ra8_probe rtt`, `ra8_probe memprobe`,
  `ra8_probe gdb`).
- **OpenOCD + GDB (`gdb-multiarch` / `arm-none-eabi-gdb`, optional):** GPL alternative for
  RAM-resident debugging (`load` into SRAM), using
  `scripts/dev/openocd/ek-ra8d2.cfg` (`ocd=1` in `just apps::hardware`).
- **SEGGER Ozone (optional GUI):** Standalone GUI debugger invoked via
  `just apps::hardware::ozone <app>` (`JLINK_SN` / `JLINK_DEVICE` in `.env`).
- **`ra8-emulator` GDB RSP, DAP & CLI debugger:** Build the standalone CLI via
  `just apps::emulator::cli-canary` (or run single-app EIL via
  `just apps::emulator::only <app>`). The emulator exposes a built-in GDB
  remote stub (`ra8_emulator app.elf --gdb <port>`, each core as a GDB thread)
  and an interactive terminal debugger (`--debug`).

Hardware wrapper scripts live in `scripts/dev/` (`flash.sh`, `debug.sh`,
`ozone.sh`, `openocd_flash.sh`, `openocd_debug.sh`), exposed via
`just apps::hardware`. Editor launch configs live in [`IDE.md`](IDE.md).

## Gotchas

- **Option-Setting and GP-OTP safety fence:** `ra8_probe` strips benign
  Option-Setting sections on flash and refuses writes to irreversible OTP,
  PBPS, POFSPS, ARC, or DLM-lock windows with exit code `3`. Do not bypass
  those guards on shared bench hardware.
- **OpenOCD has no MRAM flash driver.** RA8D2 boots from MRAM at `0x02000000`
  and upstream OpenOCD has no RA MRAM driver; use `ra8_probe` for persistent
  MRAM and FACI flash programming.
- **Cortex-M85 CPUID:** OpenOCD 0.12+ recognises M85; older builds attach but
  log `"Cortex-M unknown"`.
- **Secondary M33:** `ra8_probe gdb` exposes both Cortex-M85 and Cortex-M33
  cores on RA8D2/RA8P1. OpenOCD's `ek-ra8d2.cfg` declares only the M85 target.
- **Linux USB permissions:** Ensure your user has udev access to SEGGER J-Link
  OB (VID `1366`) or CMSIS-DAP probes (or belongs to the bench `ra8-probe`
  group).

When in doubt during hardware bring-up, use `ra8_probe`.
