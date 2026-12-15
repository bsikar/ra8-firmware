# Module tour (`libs/`)

A paragraph each on the libraries a newcomer meets first. This is a reading
order, not an index: [`libs/README.md`](../libs/README.md) lists every library
in the tree, and the public header named under "main entry points" carries the
full API with the project's mandatory Doxygen tag set.

Third-party libraries are pinned packages in `build.zig.zon` (or vendored
under `apps/shared_libs/third_party/`) and are documented as SOUP under [`docs/SOUP/`](SOUP/); they are not covered here.

## In-tree Zig module composition

All first-party Zig packages (`libs/ra8_*`, `libs/if*`, `apps/shared_libs/*`) live
strictly in-tree inside `bsikar/ra8-firmware`, wired by path dependencies in
`build.zig.zon` and consumed via direct Zig `@import`s (with thin C ABI exports
retained only where C callers remain; see [`docs/ZIG_ABI.md`](ZIG_ABI.md)).

## fw_core

Foundational primitives that every other library depends on: error
codes (`ra8_err_t`), structured logging (`ra8_log_*`), runtime asserts,
the bit-position constants used throughout the HAL, and the stack
canary supervisor. Nothing in `fw_core` touches a hardware register --
it is the project's freestanding-C runtime.

* Headers: `libs/fw_core/inc/ra8_*.h`
* Main entry points: `ra8_infrastructure_init()`, `ra8_log_init()`,
  `ra8_stack_canary_check()`.

## ra8_hal

The hand-written hardware abstraction layer for the RA8D2 on-chip
peripherals: the serial buses, the timers and PWM, analog in and out,
the interrupt and event fabric, DMA, external memory, networking,
display and camera, USB, crypto and the watchdogs -- one driver per
peripheral, over a bank of `ra8_*_regs.h` register-map headers written
from the HUM. Every driver returns `ra8_err_t` and is unit-tested against
`tests/mocks/src/ra8_fake_mmap.c`, which presents the MCU peripheral
address space as host-side RAM.

* Headers: `libs/ra8_hal/inc/ra8_*.h` and `libs/ra8_hal/inc/ra8_*_regs.h`
* Main entry points: per-peripheral `ra8_<periph>_init()` /
  `_open()` / `_deinit()`.

## ra8_board_ek_ra8d2

Board-support pinning and resource-id table for the EK-RA8D2 v1
evaluation kit: LED handles, push-button handles, on-board PMOD
mappings, and the `ra8_board_get_info()` discovery call apps use to
key off the exact board variant.

* Header: `libs/ra8_board_ek_ra8d2/inc/ra8_board_ek_ra8d2.h`
* Main entry points: `ra8_board_get_info()`, `ra8_board_led_init()`.

## ra8_mpu

Cortex-M85 Memory Protection Unit configuration helper. Lets apps
declare an MPU layout as a static `ra8_mpu_cfg_t` table at
init-time and have the helper program the regions in the right
order, then enable the MPU.

* Header: `libs/ra8_mpu/inc/ra8_mpu.h`
* Main entry points: `ra8_mpu_configure()`, `ra8_mpu_enable()`.

## ra8_nsc

TrustZone Non-Secure Callable veneers. Lives in the secure world and
exposes a curated subset of secure-side services (key vault, OTA
commit, register windows, etc.) to the non-secure firmware via the
`__attribute__((cmse_nonsecure_entry))` ABI. There is no public
header per se -- the veneer set is split across
`ra8_nsc.h`, `ra8_nsc_cgc.h`, `ra8_nsc_comms.h`, `ra8_nsc_io.h` and
`ra8_nsc_veneer.h`.

* Headers: `libs/ra8_nsc/inc/ra8_nsc_*.h`
* Main entry points: NSC veneers prefixed `ra8_nsc_*`.

## ra8_net_pal

Network platform-abstraction layer over the RA8D2 ESWM block. Owns
the DMA descriptor rings, MAC bring-up, and the byte pump up to
whatever IP stack sits above it. Stack-agnostic by design: the NetX
Duo port in `port/netxduo/` builds on it.

* Header: `libs/ra8_net_pal/inc/ra8_net_pal.h`
* Main entry points: `ra8_net_pal_init()`, `ra8_net_pal_set_mac_addr()`.

## ra8_usb_pal

USB device-mode platform-abstraction layer. Hides the FS-vs-HS
controller choice, the MSTP / clock-gate dance, and per-endpoint
software ring buffers behind a small stack-agnostic API. No USB stack is
currently compiled against this seam; a future CherryUSB, TinyUSB, or
hand-rolled adapter can bind without changing the header.

* Header: `libs/ra8_usb_pal/inc/ra8_usb_pal.h`
* Main entry points: `ra8_usb_pal_init()` / `_attach()`, then the
  per-endpoint `_ep_*` calls.

## fw_tls

Thin facade over the vendored Mbed TLS + TF-PSA-Crypto stack. Hands out
TLS sessions from a fixed-size static pool (NASA Power-of-10 Rule 3) and
translates Mbed TLS error codes into `ra8_err_t`. Higher-level apps
(HTTPS client, MQTT/TLS, OTA fetch) call into this facade instead of
pulling Mbed TLS directly.

* Header: `libs/fw_tls/inc/fw_tls.h`
* Main entry points: `fw_tls_global_init()`, then the per-session
  open / handshake / send / recv calls.

## fw_psa_crypto

Application-level facade over `tf-psa-crypto`. Wraps PSA Crypto API
key-import / sign / verify / AEAD encrypt+decrypt / random calls and
returns `ra8_err_t`. Pairs with the secure-side key vault exposed
through `ra8_nsc_key_vault`.

* Header: `libs/fw_psa_crypto/inc/fw_psa_crypto.h`
* Main entry points: `fw_psa_crypto_init()`, `fw_psa_key_import()`,
  and the `fw_psa_aead_*` pair.

## fw_ota

Over-the-air firmware update orchestrator: manifest fetch,
slot management against the dual-bank Octo-SPI flash layout, signed
image verification (delegated to `fw_psa_crypto`), and the secure-
side commit veneer in `ra8_nsc_ota`.

* Header: `libs/fw_ota/inc/fw_ota.h`
* Main entry points: `fw_ota_init()`,
  `fw_ota_check_for_update()`.

## fw_modem_at

Cellular modem AT command/response driver layered on caller-supplied byte-I/O
and monotonic-time callbacks. The production modem demo binds those callbacks
to RA8 SCI transport; tests use in-memory fakes. The module owns the line
buffer, response parser, and URC dispatcher.

* Header: `libs/fw_modem_at/inc/fw_modem_at.h`
* Main entry points: `fw_modem_at_init()`, `fw_modem_at_send_cmd()`,
  `fw_modem_at_poll()`.

## fw_c6link

The single integration boundary between this firmware and the ESP32-C6
companion radio. Owns the esp-hosted payload header and its checksum,
the serial endpoint's TLV envelope, the protobuf `Rpc` control plane
(encode, decode, UID correlation, event decode), the polled transaction
pump, the 802.3 data plane, and Wi-Fi station control. Everything
hardware-shaped sits behind a three-function transport seam, which
`port/esp-hosted/` binds to the OS-abstraction vtable on the board and
`tests/mocks/src/ra8_c6_model.c` binds to a co-processor model on the host.

The generated protobuf codec allocates, and this firmware has no heap,
so the codec is handed a bump allocator over a caller-supplied array
that is emptied after every message -- which keeps the whole control
plane inside NASA Power of 10 Rule 3.

* Headers: `libs/fw_c6link/inc/fw_c6link.h`,
  `libs/fw_c6link/inc/fw_c6link_wifi.h`,
  `libs/fw_c6link/inc/fw_c6link_transport.h`
* Main entry points: `fw_c6link_open()` and `fw_c6link_poll()` for the
  link itself, `fw_c6link_eth_send()` for the data plane, and the
  `fw_c6link_wifi_*` calls for station control.

## fw_fs

First-party FAT12/FAT16/FAT32 + exFAT filesystem (read + write) backed
by a swappable block-device interface. The platform's only filesystem
since the vendored FileX was retired. Current consumers include the
ereader storage paths, filesystem format/mount app, page cache, and RA8 I/O
demos; the ThreadX LevelX demo uses LevelX directly.

* Header: `libs/fw_fs/inc/fw_fs.h`
* Main entry points: `ra8_fs_mount()`, `ra8_fs_open()`,
  `ra8_fs_read()`, `ra8_fs_write()`.

## epub

EPUB (.epub) reader and chapter iterator. Walks the ZIP container
through miniz, parses the OPF manifest + NCX spine, and hands
chapter XHTML to `reflow` for layout.

* Header: `apps/shared_libs/fw_epub/inc/epub.h`
* Main entry points: `epub_open()`, `epub_get_chapter_count()`,
  `epub_load_chapter()`.

## reflow

HTML reflow + paginate engine for the ereader: it pages chapter content
into the viewport so the GLCDC layer can blit one page at a time. Both v1 (`fw_reflow_parse`) and v2 (`fw_reflow_v2`, backed by the
freestanding Zig `apps/shared_libs/fw_layout` engine) are first-party,
zero-heap-allocation Zig implementations, and `docs/EPUB_CONFORMANCE.md`
documents the rendered contract.

* Header: `apps/shared_libs/fw_reflow/inc/reflow.h`
* Main entry points: `reflow_init()`,
  `reflow_layout_chapter()`.

## fw_gfx

Software 2D graphics primitives for the parallel TFT: framebuffer
clear, pixel/line/rect/circle, bitmap blits, and bundled bitmap
fonts. Sits on top of the GLCDC driver in `ra8_hal`.

* Headers: `libs/fw_gfx/inc/fw_gfx{,_font,_text}.h`
* Main entry points: `fw_gfx_clear()`, `fw_gfx_line()`,
  `fw_gfx_text_out()`.

## fw_touch_cal

Resistive/capacitive touch-screen calibration utility. Runs the
classic 3- or 5-point capture sequence, computes the affine
transform, and applies it to live raw samples.

* Header: `libs/fw_touch_cal/inc/fw_touch_cal.h`
* Main entry points: `fw_touch_cal_run()`, `fw_touch_cal_apply()`.

## fw_power_profile

Power-profiling helper that inserts named region markers into the
firmware so power-rail captures (Joulescope or J-Link energy probe)
can be correlated to firmware activity. Trivially small, but used
across most of the example apps.

* Header: `libs/fw_power_profile/inc/fw_power_profile.h`
* Main entry points: `fw_power_profile_init()`,
  `fw_power_profile_mark_enter()`, `fw_power_profile_mark_exit()`.

## fw_wdt_supervisor

ThreadX-aware watchdog supervisor. Provides a per-thread check-in
registry so a hung thread starves the watchdog refresh and triggers
a reset, instead of one healthy thread keeping the watchdog happy
indefinitely. Falls back to a plain refresh path in non-RTOS apps.

* Header: `libs/fw_wdt_supervisor/inc/fw_wdt_supervisor.h`
* Main entry points: `fw_wdt_supervisor_init()`,
  `fw_wdt_supervisor_register_thread()`, `fw_wdt_supervisor_checkin()`.
