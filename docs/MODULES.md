# Module tour (`libs/`)

A paragraph each on the libraries a newcomer meets first. This is a reading
order, not an index: [`libs/README.md`](../libs/README.md) lists every library
in the tree, and each package's `src/root.zig` exposes its pure-Zig API
with inline `//!` / `///` doc comments.

Third-party libraries are pinned packages in `build.zig.zon` and are documented as SOUP under [`docs/SOUP/`](SOUP/); they are not covered here.

## In-tree Zig module composition

All first-party Zig packages (`libs/fw_arch_armv8m`, `libs/ra8_posix`,
`libs/ra8_*`, `libs/fw_*`, `libs/if*`, `apps/shared_libs/*`) live strictly in-tree
inside `bsikar/ra8-firmware` (0 first-party `.c`/`.h` files), wired by path
dependencies in `build.zig.zon` and consumed via direct Zig `@import`s (with
`export fn ... callconv(.c)` retained only at ABI/linker/ISR/TrustZone boundaries;
see [`docs/ZIG_ABI.md`](ZIG_ABI.md)).

## fw_core

Foundational primitives that every other library depends on: error
codes (`ra8_err_t`), structured logging (`ra8_log_*`), runtime asserts,
the bit-position constants used throughout the HAL, and the stack
canary supervisor. Nothing in `fw_core` touches a hardware register --
it is the project's freestanding Zig runtime.

* Module: `libs/fw_core/src/root.zig`
* Main entry points: `ra8_infrastructure_init()`, `ra8_log_init()`,
  `ra8_stack_canary_check()`.

## ra8_hal

The hand-written hardware abstraction layer for the RA8D2 on-chip
peripherals: the serial buses, the timers and PWM, analog in and out,
the interrupt and event fabric, DMA, external memory, networking,
display and camera, USB, crypto and the watchdogs -- one driver per
peripheral, over `libs/ra8_hal/src/regs/*.zig` register definitions written
from the HUM. Every driver returns `ra8_err_t` and is unit-tested against
`tests/mocks/src/ra8_fake_mmap.zig`, which presents the MCU peripheral
address space as host-side RAM.

* Modules: `libs/ra8_hal/src/ra8_hal.zig` and `libs/ra8_hal/src/regs/root.zig` (`ra8_regs`)
* Main entry points: per-peripheral `ra8_<periph>_init()` /
  `_open()` / `_deinit()`.

## ra8_board_ek_ra8d2

Board-support pinning and resource-id table for the EK-RA8D2 v1
evaluation kit: LED handles, push-button handles, on-board PMOD
mappings, and the `ra8_board_get_info()` discovery call apps use to
key off the exact board variant.

* Module: `libs/ra8_board_ek_ra8d2/src/root.zig`
* Main entry points: `ra8_board_get_info()`, `ra8_board_led_init()`.

## ra8_mpu

Cortex-M85 Memory Protection Unit configuration helper. Lets apps
declare an MPU layout as a static `ra8_mpu_cfg_t` table at
init-time and have the helper program the regions in the right
order, then enable the MPU.

* Module: `libs/ra8_mpu/src/mpu.zig`
* Main entry points: `ra8_mpu_configure()`, `ra8_mpu_enable()`.

## ra8_nsc

TrustZone Non-Secure Callable veneers. Lives in the secure world and
exposes a curated subset of secure-side services (key vault, OTA
commit, register windows, etc.) to the non-secure firmware via CMSE non-secure-callable gateway veneers.

* Module: `libs/ra8_nsc/src/root.zig` (`libs/ra8_nsc/src/ra8_nsc_*.zig`)
* Main entry points: NSC veneers prefixed `ra8_nsc_*`.

## ra8_net_pal

Network platform-abstraction layer over the RA8D2 ESWM block. Owns
the DMA descriptor rings, MAC bring-up, and the byte pump up to
whatever IP stack sits above it. Stack-agnostic by design: the first-party
pure-Zig TCP/IP stack in `libs/ra8_tcpip/` builds on it.

* Module: `libs/ra8_net_pal/src/ra8_net_pal.zig`
* Main entry points: `ra8_net_pal_init()`, `ra8_net_pal_set_mac_addr()`.

## ra8_usb_pal

USB device-mode platform-abstraction layer. Hides the FS-vs-HS
controller choice, the MSTP / clock-gate dance, and per-endpoint
software ring buffers behind a small stack-agnostic API. No USB stack is
bound via `libs/ra8_usb_core/`, the first-party pure-Zig USB core.

* Module: `libs/ra8_usb_pal/src/ra8_usb_pal.zig`
* Main entry points: `ra8_usb_pal_init()` / `_attach()`, then the
  per-endpoint `_ep_*` calls.

## fw_tls

First-party pure-Zig TLS 1.3 stack. Hands out TLS sessions from a fixed-size
static pool (NASA Power-of-10 Rule 3) and reports `ra8_err_t`.

* Module: `libs/fw_tls/src/root.zig`
* Main entry points: `fw_tls_global_init()`, then the per-session
  open / handshake / send / recv calls.

## fw_crypto

First-party pure-Zig PSA Crypto API implementation (key-import / sign /
verify / AEAD encrypt+decrypt / random) returning `ra8_err_t`. Pairs with
the secure-side key vault exposed through `ra8_nsc_key_vault`.

* Module: `libs/fw_crypto/src/fw_crypto.zig`
* Main entry points: `fw_crypto_init()`, `fw_psa_key_import()`,
  and the `fw_psa_aead_*` pair.

## fw_ota

Over-the-air firmware update orchestrator: manifest fetch,
slot management against the dual-bank Octo-SPI flash layout, signed
image verification (delegated to `fw_crypto`), and the secure-
side commit veneer in `ra8_nsc_ota`.

* Module: `libs/fw_ota/src/fw_ota.zig`
* Main entry points: `fw_ota_init()`,
  `fw_ota_check_for_update()`.

## fw_modem_at

Cellular modem AT command/response driver layered on caller-supplied byte-I/O
and monotonic-time callbacks. The production modem demo binds those callbacks
to RA8 SCI transport; tests use in-memory fakes. The module owns the line
buffer, response parser, and URC dispatcher.

* Module: `libs/fw_modem_at/src/modem_at.zig`
* Main entry points: `fw_modem_at_init()`, `fw_modem_at_send_cmd()`,
  `fw_modem_at_poll()`.

## fw_c6link

The single integration boundary between this firmware and the ESP32-C6
companion radio. Owns the esp-hosted payload header and its checksum,
the serial endpoint's TLV envelope, the protobuf `Rpc` control plane
(encode, decode, UID correlation, event decode), the polled transaction
pump, the 802.3 data plane, and Wi-Fi station control. Everything
hardware-shaped sits behind a three-function transport seam, which
`libs/fw_c6link/` and `libs/ra8_c6proto/` bind to the board transport and
`tests/mocks/src/ra8_c6_model.zig` binds to a co-processor model on the host.

The generated protobuf codec allocates, and this firmware has no heap,
so the codec is handed a bump allocator over a caller-supplied array
that is emptied after every message -- which keeps the whole control
plane inside NASA Power of 10 Rule 3.

* Module: `libs/fw_c6link/src/fw_c6link.zig`
* Main entry points: `fw_c6link_open()` and `fw_c6link_poll()` for the
  link itself, `fw_c6link_eth_send()` for the data plane, and the
  `fw_c6link_wifi_*` calls for station control.

## fw_fs

First-party FAT12/FAT16/FAT32 + exFAT filesystem (read + write) backed
by a swappable block-device interface. The platform's only filesystem
since the vendored FileX was retired. Current consumers include the
ereader storage paths, filesystem format/mount app, page cache, and RA8 I/O
demos; the ThreadX LevelX demo uses LevelX directly.

* Module: `libs/fw_fs/src/root.zig`
* Main entry points: `ra8_fs_mount()`, `ra8_fs_open()`,
  `ra8_fs_read()`, `ra8_fs_write()`.

## epub

EPUB (.epub) reader and chapter iterator. Walks the ZIP container
through miniz, parses the OPF manifest + NCX spine, and hands
chapter XHTML to `reflow` for layout.

* Module: `apps/shared_libs/fw_epub/src/epub_api.zig`
* Main entry points: `epub_open()`, `epub_get_chapter_count()`,
  `epub_load_chapter()`.

## reflow

HTML reflow + paginate engine for the ereader: it pages chapter content
into the viewport so the GLCDC layer can blit one page at a time. Both v1 (`fw_reflow_parse`) and v2 (`fw_reflow_v2`, backed by the
freestanding Zig `apps/shared_libs/fw_layout` engine) are first-party,
zero-heap-allocation Zig implementations, and `docs/EPUB_CONFORMANCE.md`
documents the rendered contract.

* Module: `apps/shared_libs/fw_reflow/src/reflow_api.zig`
* Main entry points: `reflow_init()`,
  `reflow_layout_chapter()`.

## fw_gfx

Software 2D graphics primitives for the parallel TFT: framebuffer
clear, pixel/line/rect/circle, bitmap blits, and bundled bitmap
fonts. Sits on top of the GLCDC driver in `ra8_hal`.

* Module: `libs/fw_gfx/src/fw_gfx.zig`
* Main entry points: `fw_gfx_clear()`, `fw_gfx_line()`,
  `fw_gfx_text_out()`.

## fw_touch_cal

Resistive/capacitive touch-screen calibration utility. Runs the
classic 3- or 5-point capture sequence, computes the affine
transform, and applies it to live raw samples.

* Module: `libs/fw_touch_cal/src/fw_touch_cal.zig`
* Main entry points: `fw_touch_cal_run()`, `fw_touch_cal_apply()`.

## fw_power_profile

Power-profiling helper that inserts named region markers into the
firmware so power-rail captures (Joulescope or J-Link energy probe)
can be correlated to firmware activity. Trivially small, but used
across most of the example apps.

* Module: `libs/fw_power_profile/src/fw_power_profile.zig`
* Main entry points: `fw_power_profile_init()`,
  `fw_power_profile_mark_enter()`, `fw_power_profile_mark_exit()`.

## fw_wdt_supervisor

ThreadX-aware watchdog supervisor. Provides a per-thread check-in
registry so a hung thread starves the watchdog refresh and triggers
a reset, instead of one healthy thread keeping the watchdog happy
indefinitely. Falls back to a plain refresh path in non-RTOS apps.

* Module: `libs/fw_wdt_supervisor/src/fw_wdt_supervisor.zig`
* Main entry points: `fw_wdt_supervisor_init()`,
  `fw_wdt_supervisor_register_thread()`, `fw_wdt_supervisor_checkin()`.
