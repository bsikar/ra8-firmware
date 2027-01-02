# Sprint 4 Physical HIL Matrix (`star-hil`)

This document defines the physical bench HIL targets, expected UART /
`ra8_probe memprobe` pass/fail signatures, and `star-hil` runner integration for Sprint 4 firmware
fixes (`RA8FW-2664`, `RA8FW-2665`, `RA8FW-2666`, `RA8FW-2668`).

## Bench Targets & Pass/Fail Signatures

| Board | App Directory | SW4 Profile | Probe Mode | Expected PASS Signature | Fail Signatures |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `ek-ra8d2` | `examples/ek_ra8d2/sprint4_hal_hil` | `default` | `uart_scrape` | `sprint4_hal_hil: ALL PASS` | `FAIL`, `HardFault`, `TIMEOUT` |
| `ek-ra8d2` | `examples/ek_ra8d2/sprint4_boot_gwca_hil` | `default` | `uart_scrape` | `sprint4_boot_gwca_hil: ALL PASS` | `FAIL`, `HardFault`, `TIMEOUT` |
| `ek-ra8d2` | `examples/ek_ra8d2/sprint4_storage_vault_hil` | `default` | `uart_scrape` | `sprint4_storage_vault_hil: ALL PASS` | `FAIL`, `HardFault`, `TIMEOUT` |
| `ek-ra8d2` | `examples/ek_ra8d2/fat32_atomic_demo` | `default` | `uart_scrape` | `fat32_atomic_demo: ALL PASS` | `FAIL`, `HardFault`, `TIMEOUT` |
| `ek-ra8d2` | `examples/ek_ra8d2/secure_app_vault_persist_demo` | `default` | `uart_scrape` | `secure_app_vault_persist_demo: ALL PASS` | `FAIL`, `HardFault`, `TIMEOUT` |
| `ek-ra8d2` | `examples/ek_ra8d2/sprint4_hal_power_clock_demo` | `default` | `uart_scrape` | `sprint4_hal_power_clock_demo: ALL PASS` | `FAIL`, `HardFault`, `TIMEOUT` |
| `ek-ra8d2` | `examples/ek_ra8d2/sprint4_hal_periph_demo` | `default` | `uart_scrape` | `sprint4_hal_periph_demo: ALL PASS` | `FAIL`, `HardFault`, `TIMEOUT` |
| `ek-ra8d2` | `examples/ek_ra8d2/mipi_dsi_probe` | `default` | `uart_scrape` | `mipi_dsi_probe: PASS` | `FAIL`, `HardFault`, `TIMEOUT` |
| `ek-ra8d2` | `examples/ek_ra8d2/vin_capture_demo` | `default` | `uart_scrape` | `vin_capture_demo: PASS` | `FAIL`, `HardFault`, `TIMEOUT` |
| `fpb-ra8e1` | `examples/fpb_ra8e1/clock_pwr_fpb_ra8e1` | n/a | `jlink_memprobe` | `g_clock_pwr_fpb_ra8e1_tick` advance >= 5 | stall / HardFault |
| `fpb-ra4t1` | `examples/fpb_ra4t1/clock_pwr_fpb_ra4t1` | n/a | `jlink_memprobe` | `g_clock_pwr_fpb_ra4t1_tick` advance >= 5 | stall / HardFault |

## Execution

- Contract selftest: `/bin/bash -p scripts/hil/run_sprint4_hil_matrix.sh --selftest`
- Dry-run preview: `/bin/bash -p scripts/hil/run_sprint4_hil_matrix.sh --board ek-ra8d2 --dry-run`
- Automated CI trigger: `.github/workflows/ci.yml` (`plan.outputs.run_hil` triggers `star-hil` automatically on HAL/boot/driver/example/HIL changes, `run-hil` PR label, `main` pushes, and nightly `0 6 * * *` schedules, while skipping doc-only PRs and `--test-only` dispatches).
