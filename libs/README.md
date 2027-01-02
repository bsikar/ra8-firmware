# libs/

Zig libraries, one directory per package (`build.zig` +
`build.zig.zon` + `src/`). Per [`ADR-0027`](../docs/adr/0027-portable-libraries-fw-prefix.md),
chip-agnostic portable libraries use the `fw_` prefix (with `libs/core/if` as
the neutral interface seam), and Renesas RA8-coupled libraries
use `ra8_` or `if_ra8_`. Packages are grouped by domain under
`libs/{boards,codecs,core,drivers,hal,net,os,security}/<pkg>/`; this file summarizes
layering, subsystem maps, and the enforced portability table.

Every package builds and tests via standard Zig package commands
(`zig build test`, `zig fmt --check`, and `just tests::build` from the repo
root; see [`AGENTS.md`](../AGENTS.md)). Bundled open font assets live under
`libs/os/fw_fonts/` (see [`THIRD_PARTY_LICENSES.md`](../THIRD_PARTY_LICENSES.md)).

## Layering

<img src="../docs/diagrams/repo_architecture.svg" alt="Layered Zig workspace map: portable libs/{core,os,codecs,net,security}/ packages, hardware-neutral libs/core/if seams, silicon/board libs/{hal,drivers,boards}/ drivers, and examples/ consumers" width="100%">

Dependencies flow strictly downward via explicit `build.zig.zon` path
dependencies, enforced by `scripts/checks/check_portability_gate.py`. Full ring numbering and TrustZone
world rules live in [`docs/RING_AND_WORLD.md`](../docs/RING_AND_WORLD.md).

## Families Above the HAL

- **Foundation and hardware:** Error codes, logging, time, pin validation,
  Armv8-M primitives, and peripheral facades (`fw_core`, `fw_arch_armv8m`,
  `ra8_hal`, `ra8_io`).
- **Memory:** Zero-heap arenas, slabs, and software caches (`fw_mem`,
  `fw_cache_store`).
- **Content pipeline:** Image/archive codecs, text layout, and TrueType font
  rasterization (`libs/codecs/fw_{imgdec,jpeg,webp,layout,ttf,unarch,deflate,xz,compress}`).
  EPUB/comic reader stacks live in [`bsikar/ra8-dap-ereader`](https://github.com/bsikar/ra8-dap-ereader);
  standalone PDF/DjVu and offline Marian NMT translation stacks live in
  [`bsikar/fw-pdf`](https://github.com/bsikar/fw-pdf) and
  [`bsikar/fw-translate`](https://github.com/bsikar/fw-translate).
- **UI:** Interaction core, widget tree, box layout, and loadable app runtime
  (`fw_ui`, `fw_box`, `fw_widget`, `fw_app`).
- **Capture, sensors, and off-chip ICs:** Audio, camera, IMU, and portable
  external IC drivers behind injected bus seams (`fw_audio`, `fw_camera`,
  `fw_lsm6dso`, `fw_ov5640`, `fw_drv_*`, `ra8_ext_ic`).
- **System services and connectivity:** RTOS, TLS 1.3, PSA crypto, TCP/IP,
  USB, BLE, Wi-Fi/C6 link, OTA, DFU, watchdog, and power management.

## Subsystem Coupling Maps

Zig package coupling maps under `docs/diagrams/`:

- [System map](../docs/diagrams/system_map.svg) -- dual-core RA8D2, TrustZone S/NS split, loadable modules, ESP32-C6 link, and `examples/` categories.
- [RTOS modules](../docs/diagrams/rtos_modules.svg) -- `.fwapp` Ed25519 verify, capability grant, W^X MPU arena, `SVC` syscall gate, and IPC queues.
- [I/O fabric](../docs/diagrams/io_fabric.svg) -- `ra8_io`, `libs/core/if` seams, `fw_fs`, and storage/bus adapters.
- [Book pipeline](../docs/diagrams/book_pipeline.svg) -- EPUB, PDF, and comics through compiled containers and codecs.
- [Display and render](../docs/diagrams/display_render.svg) -- reflow/widget/graphics stack alongside the independent display PAL.
- [Networking](../docs/diagrams/networking.svg) -- TLS 1.3, TCP/IP, BLE, Wi-Fi, and the `fw_c6link`/`ra8_c6proto` radio boundary.
- [Memory hierarchy](../docs/diagrams/memory_hierarchy.svg) -- arenas, caches, and storage consumers.
- [Security and TrustZone](../docs/diagrams/security_tz.svg) -- `fw_secure_app`, `ra8_nsc` veneers, secure boot, DFU, and `fw_crypto`.
- [Audio and camera](../docs/diagrams/audio_camera.svg) -- sparse by construction; transports arrive as injected vtables.

## Portability

Classes reflect actual import edges (`portable` imports only `fw_core`,
`if`, and other portable packages; `port-through-interface` uses an
adapter seam; `RA8-only` binds HAL, NSC, board, MPU, or TrustZone directly).
External `build.zig.zon` dependencies (`fw_rpc` `v0.1.3` from `bsikar/fw-rpc` and
`ra8_target_model` `v0.1.5` from `bsikar/ra8-target-model`) live in standalone
repositories rather than `libs/`. Portability and import boundaries across all
91 in-tree packages are enforced by `scripts/checks/check_portability_gate.py` and
`just checks::multiarch-ports`.

| Library | Class | Decided by |
|---|---|---|
| `if` | portable | fw_core only; this directory is the seam itself |
| `fw_app` | portable | fw_core, fw_widget |
| `fw_batt` | portable | fw_core only |
| `fw_box` | portable | fw_core, fw_ui |
| `fw_c6link` | portable | fw_core only; transport arrives as injected vtables |
| `fw_cache_store` | portable | fw_core only; software cache, not the chip cache controller |
| `fw_core` | portable | no library imports |
| `ra8_devcfg` | RA8-only | binds ra8_hal extra-MRAM write directly |
| `fw_epd_cal` | portable | fw_core only |
| `fw_fonts` | portable | no library imports; font blob plus a generated header |
| `fw_fs` | portable | fw_core only |
| `fw_gfx` | portable | fw_core only |
| `fw_imgdec` | portable | no library imports (includes Zig BMP/PNG/JPEG codec + C ABI fabric) |
| `fw_jpeg` | portable | fw_core, fw_imgdec |
| `fw_keyboard` | portable | fw_core, fw_ui |
| `fw_mem` | portable | fw_core only |
| `fw_modem_at` | portable | fw_core only; UART arrives as injected vtables |
| `ra8_net_pal` | RA8-only | Ethernet PAL wrapper directly bound to ra8_hal.eth |
| `fw_net_policy` | portable | fw_core only |
| `fw_ota` | portable | fw_core, fw_update |
| `fw_power_profile` | portable | fw_core only |
| `fw_crypto` | portable | fw_core only |
| `ra8_rot` | RA8-only | binds ra8_hal ARC/extra-MRAM/RSIP primitives directly |
| `ra8_rot_launch` | RA8-only | root launch gate binds ra8_dfu directly |
| `fw_rpc_rtos` | portable | no import edges; transport arrives as injected vtables |
| `ra8_sdfont` | RA8-only | card/SPI bring-up binds ra8_hal SCI Simple-SPI and PFS routing |
| `ra8_sdmmc_spi` | RA8-only | built-in SCI Simple-SPI factory binds ra8_hal PFS and SCI-SPI |
| `fw_secure_app` | portable | fw_core only |
| `fw_tls` | portable | no library imports; freestanding Zig TLS 1.3 core |
| `fw_touch_cal` | portable | fw_core only |
| `fw_ui` | portable | fw_core only |
| `fw_update` | portable | fw_core only |
| `fw_wdt_supervisor` | portable | OS-agnostic `fw_os` supervisor policy; WDT kick arrives via `Cfg.refresh` / `set_refresh_hook` |
| `fw_widget` | portable | fw_core, fw_ui, fw_box |
| `fw_wifi` | portable | fw_core, fw_c6link |
| `fw_xml` | portable | bounded XML writer and pull XML reader |
| `if_ra8_vfs` | port-through-interface | composes portable fw_fs; inherits ra8_io's block backends |
| `fw_audio` | portable | fw_core only; the RA8 PDM source adapter lives in ra8_hal |
| `fw_camera` | portable | fw_core only; the RA8 CEU source adapter and OV5640-CEU open helper live in ra8_hal |
| `fw_camera_io` | portable | fw_core, fw_camera, and `if`'s stream seam |
| `fw_ftl` | portable | fw_core and `if`'s blockdev seam |
| `fw_lsm6dso` | portable | fw_core and `if`'s I2C bus_ops seam |
| `fw_ov5640` | portable | fw_core and `if`'s I2C bus_ops seam |
| `if_ra8_cgc` | RA8-only | the per-chip clock interface implementation; imports ra8_hal |
| `if_ra8_gpt` | RA8-only | the per-chip timer/pwm implementation; programs GPT registers directly, no HAL dep |
| `ra8_board_ek_ra8d2` | RA8-only | board pinout over ra8_hal drivers |
| `ra8_board_ra8p1` | RA8-only | board pinout over ra8_hal, ra8_mpu, the cache controller |
| `ra8_dfu` | RA8-only | ra8_usb device driver from ra8_hal |
| `ra8_dfu_device` | RA8-only | ra8_dfu plus the ra8_usb driver |
| `ra8_display_pal` | RA8-only | ra8_glcdc driver from ra8_hal |
| `ra8_hal` | RA8-only | the MMIO layer itself |
| `ra8_io` | RA8-only | hosts the blockdev/stream seams but its backends include ra8_hal (xspi, sdhi, spi) |
| `ra8_mpu` | RA8-only | RA8 MPU |
| `ra8_nsc` | RA8-only | the NSC veneer layer over ra8_hal and the board |
| `ra8_tz_secure_boot` | RA8-only | TrustZone secure boot over ra8_hal |
| `ra8_usb_pal` | RA8-only | ra8_usb driver from ra8_hal |
| `ra8_board_fpb_ra4t1` | RA8-only | board support pins and clock config (RA4T1) |
| `ra8_board_fpb_ra8e1` | RA8-only | board support pins and clock config (RA8E1) |
| `ra8_ble_host` | RA8-only | Zig BLE host stack over ra8_hal |
| `ra8_c6proto` | RA8-only | ESP-Hosted RA8 SPI/GPIO/board pins over fw_c6link wire headers |
| `ra8_wear_level` | RA8-only | NOR/NAND flash wear-leveling driver over ra8_board_* XSPI |
| `fw_npu` | portable | Zig Ethos-U55 command stream & Vela parser |
| `fw_rtos` | portable | freestanding RTOS kernel; ARMv8-M SCS/MPU MMIO allowed |
| `ra8_tcpip` | RA8-only | Zig TCP/IP stack over ra8_io / ra8_hal Ethernet |
| `fw_ttf` | portable | Zig TrueType font parser & rasterizer |
| `ra8_usb_core` | RA8-only | Zig USB DCD/HCD and class stack over ra8_hal USB driver |
| `fw_arch_armv8m` | portable | no library imports; shared Armv8-M PPB/SCS/NVIC/SysTick primitives |
| `fw_board_rp2350` | portable | `if` only; RP2350 implementation of portable `fw_if` seams |
| `fw_diag` | portable | fw_log only; chip-agnostic diagnostics helpers |
| `fw_log` | portable | no library imports; Zig logging facade |
| `ra8_posix` | RA8-only | imports ra8_io alongside if, fw_mem, fw_core |
| `fw_compress` | portable | fw_deflate only |
| `fw_unarch` | portable | fw_core, fw_imgdec, fw_compress, fw_xz |
| `fw_webp` | portable | fw_core, fw_imgdec, fw_mem |
| `fw_deflate` | portable | freestanding Zig DEFLATE core |
| `fw_layout` | portable | freestanding text layout engine |
| `fw_xz` | portable | freestanding XZ/LZMA2 decoder |
| `fw_drv_audio` | portable | bus-trait audio IC drivers (DAC/ADC/amp/BT/USB bridge) |
| `fw_drv_camera` | portable | bus-trait camera IC drivers |
| `fw_drv_comms` | portable | bus-trait communications IC drivers |
| `fw_drv_display` | portable | bus-trait e-ink/touch/frontlight/flash IC drivers |
| `fw_drv_ext` | portable | portable off-chip IC driver helpers and bus adapters |
| `fw_drv_power` | portable | bus-trait PMIC/charger/fuel-gauge IC drivers |
| `fw_drv_rtc` | portable | bus-trait external RTC IC drivers |
| `fw_drv_sensors` | portable | bus-trait environmental and motion sensor IC drivers |
| `ra8_ext_ic` | RA8-only | RA8 board/HAL off-chip IC helpers and register maps |
| `fw_os` | portable | OS service lifecycle and app orchestration |
| `fw_os_audio` | portable | OS audio service over `fw_audio` and `fw_rpc` |
| `fw_os_diagnostics` | portable | OS diagnostics and telemetry service |
| `fw_os_security` | portable | OS security and vault orchestration service |
| `fw_os_sync` | portable | OS sync service (OPDS/KOSync/LAN) |

## Adding a Library

Create a new directory only for a distinct library boundary (own namespace,
ring/world, and non-overlapping responsibility); hardware peripheral drivers
belong inside `libs/hal/ra8_hal/`. Tag every source header per
[`docs/RING_AND_WORLD.md`](../docs/RING_AND_WORLD.md), use the `fw_` prefix
for portable packages or `ra8_`/`if_ra8_` for RA8-specific packages, and
register the package in the `## Portability` table above.
