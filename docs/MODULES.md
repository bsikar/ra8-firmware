# Module Tour (`libs/`)

A guided reading order for the core packages a newcomer meets first. This is a
tour, not an exhaustive index: [`libs/README.md`](../libs/README.md) holds the
authoritative portability classification and subsystem maps, and each package's
`src/root.zig` documents its pure-Zig API inline with `//!` / `///` comments.

External build/co-processor components are documented as SOUP under
[`docs/third_party/`](third_party/).

## In-Tree Zig Module Composition

All first-party Zig packages (`libs/core/fw_arch_armv8m`, `libs/core/ra8_posix`,
`libs/{core,os,drivers,boards,hal,codecs,net,security}/*`) live strictly
in-tree (0 first-party `.c`/`.h` files), wired via `build.zig.zon` path
dependencies and direct Zig `@import`s. `export fn ... callconv(.c)` is
retained only at linker, ISR, TrustZone NSC, and cross-unit ABI boundaries
([`docs/ZIG_ABI.md`](ZIG_ABI.md)).

## Loadable RTOS Modules (`.fwapp`)

Loadable applications run above the resident `fw_rtos` base image inside
MPU-enforced W^X arenas, verified with Ed25519 before admission and mediated
through a capability-checked `SVC` syscall gate and IPC queues/mailboxes:

<img src="diagrams/rtos_modules.svg" alt="Loadable RTOS module lifecycle: .fwapp Ed25519 verification, capability grant, W^X MPU arena, SVC syscall gate, and IPC queue/mailbox" width="100%">

See [`APP_SDK.md`](APP_SDK.md) for the `.fwapp` v3 container, capability
sandbox, dual-slot installer, watchdog supervision, and syscall ABI (`1..25`),
and [`APP_API.md`](APP_API.md) for the low-level `fw_app_api_t` trap dispatch
and `extern` struct layouts.

## Core Packages

### `fw_core`
Foundational hardware-free primitives every other library depends on: error
codes (`ra8_err_t`), structured logging (`ra8_log_*`), runtime asserts,
bit-position constants, freestanding memory/string primitives, and stack
canaries (`libs/core/fw_core/src/root.zig`).

### `ra8_hal`
Hand-written hardware abstraction layer for RA8 on-chip peripherals (serial
buses, timers/PWM, ADC/DAC, ICU/ELC, DMA, OSPI/SDRAM, Ethernet, GLCDC/CEU, USB,
crypto, watchdogs) over HUM-derived register definitions in
`libs/hal/ra8_hal/src/regs/*.zig` (`ra8_regs`). Drivers return `ra8_err_t` and are
unit-tested on the host against `tests/mocks/src/ra8_fake_mmap.zig`
(`libs/hal/ra8_hal/src/ra8_hal.zig`).

### `ra8_board_ek_ra8d2` (and `ra8_board_*`)
Board pin tables, boot defaults, linker scripts, and `ra8_board_get_info()`
discovery (`libs/boards/ra8_board_ek_ra8d2/src/root.zig`).

### `ra8_mpu` & `ra8_nsc`
- `ra8_mpu`: Cortex-M85 MPU configuration from static `ra8_mpu_cfg_t` tables
  (`libs/hal/ra8_mpu/src/mpu.zig`).
- `ra8_nsc`: TrustZone Non-Secure-Callable gateway veneers bridging `{World: S}`
  and `{World: NS}` (`libs/security/ra8_nsc/src/root.zig`; see
  [`RING_AND_WORLD.md`](RING_AND_WORLD.md)).

### Networking, USB, and Security (`ra8_net_pal`, `ra8_usb_pal`, `fw_tls`, `fw_crypto`, `fw_ota`, `fw_c6link`, `fw_modem_at`)
- `ra8_net_pal` / `ra8_tcpip`: Ethernet ESWM DMA ring PAL and pure-Zig TCP/IP
  stack (`libs/net/ra8_net_pal/src/ra8_net_pal.zig`).
- `ra8_usb_pal` / `ra8_usb_core`: FS/HS USB PAL and pure-Zig USB device/host
  core (`libs/drivers/ra8_usb_pal/src/ra8_usb_pal.zig`).
- `fw_tls` & `fw_crypto`: First-party zero-heap TLS 1.3 and PSA Crypto API
  implementations (`libs/security/fw_tls/src/root.zig`,
  `libs/security/fw_crypto/src/fw_crypto.zig`).
- `fw_ota`: In-app dual-bank OTA orchestrator using `fw_crypto` and
  `ra8_nsc_ota` (`libs/os/fw_ota/src/fw_ota.zig`).
- `fw_c6link`: Single integration boundary to the ESP32-C6 co-processor over a
  pluggable transport seam (`libs/net/fw_c6link/src/fw_c6link.zig`; see
  [`libs/net/fw_c6link/README.md`](../libs/net/fw_c6link/README.md)).
- `fw_modem_at`: Cellular AT command parser and URC dispatcher over injected
  byte-I/O and time callbacks (`libs/net/fw_modem_at/src/modem_at.zig`).

### Storage (`fw_fs`, `ra8_io`, `fw_ftl`, `ra8_wear_level`)
- `fw_fs`: First-party FAT12/FAT16/FAT32 + exFAT filesystem over a swappable
  block-device seam (`libs/core/fw_fs/src/root.zig`).
- `ra8_io`: Central peripheral-agnostic I/O fabric (block devices, VFS mounts,
  SPI/I2C bus facades, streams; [`libs/core/ra8_io/README.md`](../libs/core/ra8_io/README.md)).
- `fw_ftl` / `ra8_wear_level`: On-chip MRAM FTL and pure-Zig NOR/NAND
  wear-leveling store (`libs/core/fw_ftl/`, `libs/drivers/ra8_wear_level/`).

### Reader, Graphics, and System Utilities
- `fw_ttf`, `fw_layout`, `fw_imgdec`, `fw_gfx`, `fw_widget`, `fw_touch_cal`:
  Freestanding TrueType rasterizer, text layout engine, zero-heap image codecs,
  2D graphics, widgets, and touch calibration (see [`READER_FORMATS.md`](READER_FORMATS.md)
  and [`EPUB_CONFORMANCE.md`](EPUB_CONFORMANCE.md)). E-reader application
  packages (`fw_epub`, `fw_reflow`, `fw_comic`, etc.) live in
  [`bsikar/ra8-dap-ereader`](https://github.com/bsikar/ra8-dap-ereader);
  standalone PDF/DjVu and offline translation packages live in
  [`bsikar/fw-pdf`](https://github.com/bsikar/fw-pdf) and
  [`bsikar/fw-translate`](https://github.com/bsikar/fw-translate).
- `fw_power_profile` & `fw_wdt_supervisor`: Power-rail region markers and
  per-thread watchdog check-in supervision (`libs/drivers/fw_power_profile/`,
  `libs/os/fw_wdt_supervisor/`).
