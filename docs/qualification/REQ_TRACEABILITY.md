# SIL-3 / DO-178C Bidirectional Requirements Traceability Matrix

This matrix provides bidirectional traceability between firmware requirements,
implementation modules, host unit tests, standalone EIL examples, and physical
`star-hil` bench suites (`RA8FW-2478`, `RA8FW-2664`, `RA8FW-2665`, `RA8FW-2666`).

## Forward & Reverse Traceability Table

| Req ID | Subsystem / Contract | Implementation | Host Unit Tests | Standalone EIL Example(s) | Physical HIL Bench | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `REQ-PORT-008` | Secure NSC logging veneer (`ra8_nsc_log_emit`) | `libs/security/ra8_nsc/src/ra8_nsc_log.zig` | `tests/net/tests/ra8_nsc.zig` (`REQ-PORT-008`) | `examples/ek_ra8d2/tz_rtos_demo` | `tz_rtos_demo` (`star-hil`) | Verified (Unit + EIL) |
| `REQ-PORT-009` | Secure peripheral substrate bring-up (`ra8_nsc_periph_init`) | `libs/security/ra8_nsc/src/ra8_nsc_periph_init.zig` | `tests/net/tests/ra8_nsc.zig`, `tests/net/tests/ra8_nsc_periph_init_cov.zig` (`REQ-PORT-009`) | `examples/ek_ra8d2/tz_rtos_demo` | `tz_rtos_demo` (`star-hil`) | Verified (Unit + EIL) |
| `REQ-MEDIA-MIPI` | MIPI D-PHY / DSI-2 / CSI-2 direct HAL lifecycle | `libs/hal/ra8_hal/src/direct/mipi_*.zig` | `tests/hal/tests/ra8_mipi_*.zig` | `examples/ek_ra8d2/mipi_dsi_probe` | `mipi_dsi_probe` (`star-hil`) | Verified (Unit + EIL) |
| `REQ-MEDIA-VIN` | VIN CSI-2 video capture & preclip/scaling HAL | `libs/hal/ra8_hal/src/vin.zig` | `tests/hal/tests/ra8_vin.zig` | `examples/ek_ra8d2/vin_capture_demo` | `vin_capture_demo` (`star-hil`) | Verified (Unit + EIL) |
| `REQ-HAL-S4-CLK` | CGC/PLL, PVD/LVD, VREG, PWR register/unlock invariants | `libs/hal/ra8_hal/src/{direct/cgc,lvd,vreg,direct/pwr}.zig` | `tests/hal/tests/ra8_{cgc,lvd,vreg,pwr}.zig` | `examples/ek_ra8d2/sprint4_hal_power_clock_demo`, `examples/fpb_ra8e1/clock_pwr_fpb_ra8e1`, `examples/fpb_ra4t1/clock_pwr_fpb_ra4t1` | `examples/ek_ra8d2/sprint4_hal_hil` | Verified (Unit + EIL); HIL staged |
| `REQ-HAL-S4-PERIPH` | I3C, SDHI, ACMPHS, TSN, WDT1/POEG, DMAC/IPC fixes | `libs/hal/ra8_hal/src/{i3c_*,direct/sdhi,acmphs,tsn,direct/dmac,internal/ipc}.zig` | `tests/hal/tests/ra8_{i3c,sdhi,acmphs,tsn,wdt,poeg,dmac,ipc_irq}.zig` | `examples/ek_ra8d2/sprint4_hal_periph_demo` | `examples/ek_ra8d2/sprint4_hal_hil` | Verified (Unit + EIL); HIL staged |
| `REQ-FS-ATOMIC` | FAT32 `AtomicFileWriter` power-loss orphan reclaim & dir extension | `libs/drivers/fw_drv_comms/src/fat32_atomic.zig` | `libs/drivers/fw_drv_comms/src/fat32_atomic.zig` (inline unit tests) | `examples/ek_ra8d2/fat32_atomic_demo` | `examples/ek_ra8d2/sprint4_storage_vault_hil` | Verified (Unit + EIL); HIL staged |
| `REQ-SEC-VAULT` | `fw_secure_app` persistent wrapped vault across reboot | `libs/security/fw_secure_app/src/internal/vault.zig` | `libs/security/fw_secure_app/src/internal/vault.zig`, `tests/security/tests/ra8_key_vault.zig` | `examples/ek_ra8d2/secure_app_vault_persist_demo` | `examples/ek_ra8d2/sprint4_storage_vault_hil` | Verified (Unit + EIL); HIL staged |
| `REQ-BOOT-ISO` | Boot MPU/SAU isolation, Code-MRAM XN/flash write, GWCA 32B descriptors | `libs/hal/ra8_hal/src/{boot/system_init,flash,internal/sau,internal/eth_gwca_queue}.zig` | `tests/hal/tests/ra8_{sau,flash,eth_gwca}.zig` | `examples/ek_ra8d2/mpu_boot_map_hal`, `examples/ek_ra8d2/eth_hal_bringup` | `examples/ek_ra8d2/sprint4_boot_gwca_hil` | Verified (Unit + EIL); HIL staged |

## Open Qualification Blockers

1. **Zig structural statement/branch/MC-DC coverage (0% -> target 100%):** Tracked by external emulator dependency **`RA8EMU-1415`** (execution-trace / branch-coverage instrumentation in `bsikar/ra8-emulator`). Once `RA8EMU-1415` lands, wire `zig build coverage` to replace the retired C-era `regen_mcdc_gaps.py` (ADR-0004).
2. **Physical `star-hil` silicon release restamp:** Tracked by **`RA8FW-2667`** (triggered automatically on `star-hil` after PR merge via `.github/workflows/ci.yml` `run_hil` gating).
