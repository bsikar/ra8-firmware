# libs/

The project's standard library: hand-written, first-party C, one directory per
library. `ra8_` is the C symbol namespace, not a directory-naming habit -- a
directory `ra8_foo/` owns the `ra8_foo_*` functions and types and the
`k_ra8_foo_*` enum values, per [`docs/STYLE_GUIDE.md`](../docs/STYLE_GUIDE.md).
`ls libs/` is the registry; nothing in this file restates it.

Two directories are exempt from the coding-style rules. `third_party/` is
vendored SOUP (Software of Unknown Provenance) and keeps its upstream
conventions; its component justifications live under
[`docs/SOUP/`](../docs/SOUP/) and MC/DC re-test is waived there. `ra8_fonts/`
carries the prefix because it owns the font blob symbols, but it is data plus a
generated header, not hand-authored code.

## Layering

```mermaid
graph TD
    DOM["domain, UI, content, sensors"]
    PAL["PALs and fabrics"]
    NSC["ra8_nsc<br/>the only place cmse_nonsecure_entry is allowed"]
    HAL["ra8_hal<br/>HUM-derived register layouts + drivers<br/>the only layer that touches MMIO"]
    CORE["ra8_core<br/>pure C, no hardware, identical on the unit-test host"]

    DOM --> PAL
    DOM --> NSC
    PAL --> HAL
    NSC --> HAL
    HAL --> CORE
```

Code may depend on anything lower, never on anything higher. The bottom edge is
enforced: `scripts/checks/check_core_layering.py` fails the build if anything
under `ra8_core` includes a header owned by another library. Full ring numbering
and the `{World: S/NS/NSC}` TrustZone tag every Ring-3+ file carries are in
[`docs/RING_AND_WORLD.md`](../docs/RING_AND_WORLD.md).

## The families above the HAL

A library's own file-header `@par Tag` is authoritative for its ring and world.
The grouping below is a reading aid for someone opening `ls libs/` for the
first time.

- **Foundation and hardware.** Error codes, logging, time, the pin validator
  and the fault handlers; the register headers derived from the Hardware User's
  Manual and every peripheral driver over them; the MPU, the TrustZone veneers
  and secure boot; and one board-support directory per target board, which owns
  that board's pinout so no app hand-encodes a pin.
- **I/O, storage and networking.** A peripheral-agnostic I/O fabric that
  everything storage-shaped goes through, the filesystem and flash-translation
  layers under it, platform abstraction layers below the vendored Ethernet, USB
  and display stacks, and a single boundary library to the companion radio.
- **Memory.** Zero-heap arenas, slabs and caches. Nothing above them allocates.
- **Content pipeline.** Markup and image decoding, reflow and pagination, the
  compiled-book containers, and the comic and long-strip readers.
- **UI.** The interaction core, the widget tree, allocation-free box-model
  layout, and the application framework the shell is built from.
- **Capture and sensors.** Camera, audio and IMU facades, each with its
  concrete device driver behind an injected seam rather than compiled in.
- **System services.** The DFU bootloader core, OTA orchestration, the watchdog
  supervisor, and the power and battery policies.

## Coupling maps

Who actually includes whom, derived from the `#include` edges between `libs/`
and `port/` -- not from static source inspection across `build.zig.zon` and header includes. The number on each arrow is how many files carry that edge.

- [I/O fabric](../docs/diagrams/io_fabric.svg) -- `ra8_io` and the adapters above it, down to `ra8_fs` and the SD driver.
- [Book pipeline](../docs/diagrams/book_pipeline.svg) -- EPUB and comics into a paged container; the densest cluster in the tree.
- [Display and render](../docs/diagrams/display_render.svg) -- The widget/reflow stack, and the display PAL that shares no edge with it.
- [Networking](../docs/diagrams/networking.svg) -- Everything converging on `ra8_c6link`, the one boundary to the radio.
- [Memory hierarchy](../docs/diagrams/memory_hierarchy.svg) -- Arenas and caches, and the libraries that reach for them.
- [Security and TrustZone](../docs/diagrams/security_tz.svg) -- The NSC veneers, the secure app, and the DFU/root-of-trust chain.
- [Audio and camera](../docs/diagrams/audio_camera.svg) -- Sparse on purpose: the transports arrive as injected vtables.

The whole system, cores and all, is in
[`docs/diagrams/system_map.svg`](../docs/diagrams/system_map.svg).

## Portability

Which libraries would survive a port to another MCU (TI, ESP32-C, RX72N): the
portability classification. Classes come from the import edges, not from
intent. `portable` imports nothing outside `ra8_core` and the other portable
libraries. `port-through-interface` touches hardware only through an interface
that lives in a non-portable home today, so it is one seam move from portable.
`RA8-only` carries a direct HAL, NSC, board, MPU, TrustZone or cache
dependency, or is itself a per-chip implementation of an `if_` interface. The
last column names the edge that sets the class. The portability build gate enforces the
`portable` rows against drift. Run it with `just checks::portability` (or
`python3 tools/check_portability.py`, `RA8_ZIG` picks the toolchain): it
re-reads this table as the source of truth, rejects any portable row whose
include or import names a non-portable library or a vendor SDK header (FSP,
BSP, CMSIS), ast-checks every Zig source under the portable rows, and compiles
the portable C rows for the host, riscv32 (ESP32-C) and thumbv7em
(TI / Cortex-M4). Freestanding targets compile against a minimal libc-header
shim in tools/portability_gate_libc; a real port supplies its own libc, so the
gate checks ISA/semantics portability, not libc availability. Semantic Zig cross-target builds run behind `--image-builds`: the real freestanding image build for each portable library with a build.zig, riscv32-freestanding-none and thumb-freestanding-eabi cortex_m4, ReleaseSmall, via `just checks::portability-image-builds`.

> **Naming decision ([ADR-0027](../docs/adr/0027-portable-libraries-fw-prefix.md) / `RA8FW-974`):**
> Portable libraries adopt the uniform `fw_` prefix (keeping `libs/if` and
> `libs/if_stub` as-is and reserving `ra8_*` / `if_ra8_*` strictly for
> RA8-coupled code), strictly in-tree with zero compatibility aliases.
> Table row and directory names below stay unchanged until `RA8FW-1641` / `RA8FW-301` execute.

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
| `fw_fmt` | portable | fw_core, fw_imgdec; decoder backends supplied via C ABI seams |
| `fw_fonts` | portable | no library imports; font blob plus a generated header |
| `fw_fs` | portable | fw_core only |
| `fw_gfx` | portable | fw_core only |
| `fw_imgdec` | portable | no library imports (includes pure-Zig BMP/PNG/JPEG codec + C ABI fabric) |
| `fw_jpeg` | portable | fw_core, fw_imgdec |
| `fw_keyboard` | portable | fw_core, fw_ui |
| `fw_mem` | portable | fw_core only |
| `fw_modem_at` | portable | fw_core only; UART arrives as injected vtables |
| `ra8_net_pal` | RA8-only | Ethernet PAL wrapper directly bound to ra8_hal.eth |
| `fw_net_policy` | portable | fw_core only |
| `fw_num` | portable | no library imports |
| `fw_ota` | portable | fw_core, fw_update |
| `fw_power_profile` | portable | fw_core only |
| `fw_psa_crypto` | portable | fw_core only |
| `ra8_rot` | RA8-only | binds ra8_hal ARC/extra-MRAM/RSIP primitives directly |
| `ra8_rot_launch` | RA8-only | root launch gate binds ra8_dfu directly |
| `fw_rpc` | portable | no import edges; transport arrives as injected vtables |
| `fw_rpc_tx` | portable | no import edges; transport arrives as injected vtables |
| `ra8_sdfont` | RA8-only | card/SPI bring-up binds ra8_hal SCI Simple-SPI and PFS routing |
| `ra8_sdmmc_spi` | RA8-only | built-in SCI Simple-SPI factory binds ra8_hal PFS and SCI-SPI |
| `fw_secure_app` | portable | fw_core only |
| `fw_tls` | portable | no library imports; pure-Zig TLS 1.3 core + `ra8_tls_*` C ABI |
| `fw_touch_cal` | portable | fw_core only |
| `fw_translate` | portable | fw_core, fw_widget, fw_gfx |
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
| `if_ra8_dma` | RA8-only | the per-chip DMA interface implementation; imports ra8_hal |
| `if_ra8_gpio` | RA8-only | the per-chip GPIO interface implementation; imports ra8_hal |
| `if_ra8_gpt` | RA8-only | the per-chip timer/pwm implementation; programs GPT registers directly, no HAL dep |
| `if_ra8_i2c` | RA8-only | the per-chip I2C interface implementation; imports ra8_hal |
| `if_ra8_rng` | RA8-only | the per-chip RNG interface implementation; imports ra8_hal |
| `if_ra8_spi` | RA8-only | the per-chip SPI interface implementation; imports ra8_hal |
| `if_ra8_uart` | RA8-only | the per-chip UART interface implementation; imports ra8_hal |
| `if_stub` | portable | the slice-5 proof binding: stub `fw_if_*` implementations for the proof target; imports `if` only |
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
| `ra8_target_model` | RA8-only | RA8 memory-map and chip register model |
| `ra8_ble_host` | RA8-only | BLE host stack over ra8_hal/inc |
| `ra8_c6proto` | RA8-only | ESP-Hosted RA8 SPI/GPIO/board pins over fw_c6link wire headers |
| `ra8_levelx` | RA8-only | LevelX NOR driver over ra8_board_* XSPI |
| `fw_npu` | portable | pure-Zig Ethos-U55 command stream & Vela parser |
| `fw_rtos` | portable | freestanding RTOS kernel; ARMv8-M SCS/MPU MMIO allowed |
| `ra8_tcpip` | RA8-only | NetX Duo driver over ra8_io / ra8_hal Ethernet |
| `fw_ttf` | portable | pure-Zig TrueType font parser & rasterizer |
| `ra8_usb_core` | RA8-only | USBX DCD/HCD over ra8_hal USB driver |
| `apps/shared_libs/fw_book` | portable | fw_core, fw_mem only |
| `apps/shared_libs/fw_comic` | portable | fw_core, fw_mem, fw_imgdec, unarch, jof |
| `apps/shared_libs/fw_compress` | portable | zig_deflate only |
| `apps/shared_libs/fw_epub` | portable | fw_core, fw_fs, fw_mem, jof, fw_xml |
| `apps/shared_libs/fw_jof` | portable | fw_core, fw_imgdec, fw_jpeg, compress |
| `apps/shared_libs/fw_longstrip` | portable | fw_core, fw_mem, jof |
| `apps/shared_libs/fw_rabook_compile` | portable | fw_core, fw_fs, fw_imgdec, fw_jpeg, webp, fw_xml |
| `apps/shared_libs/fw_rabook_import` | portable | fw_core, fw_fs, fw_imgdec, fw_jpeg, fw_mem, book, compress, epub, rabook_compile, reflow, webp, fw_xml |
| `apps/shared_libs/fw_reflow` | portable | zig_layout only |
| `apps/shared_libs/fw_unarch` | portable | fw_core, fw_imgdec, compress, zig_xz |
| `apps/shared_libs/fw_webp` | portable | fw_core, fw_imgdec, fw_mem |
| `apps/shared_libs/fw_deflate` | portable | freestanding DEFLATE/miniz core |
| `apps/shared_libs/fw_layout` | portable | freestanding text layout engine |
| `apps/shared_libs/fw_xz` | portable | freestanding XZ/LZMA2 decoder |
| `apps/shared_libs/fw_zoom` | portable | fw_core, fw_mem, fw_gfx, book |

Findings the port work should act on:

- `ra8_i2c_bus_ops.h` and `ra8_spi_bus_ops.h` live in `ra8_hal/inc`, and
  `ra8_io`'s blockdev/stream ops are the other half of the seam. Consumers
  that only touch these (`ra8_lsm6dso`, `ra8_ov5640`, `ra8_ftl`) are one
  header move from portable; homing the seam headers in `libs/if` is slice 3
  work.
- The capture facades keep their drivers behind injected seams, but the
  in-tree PDM and CEU source adapters import HAL types in public headers, so
  the libraries fail an import gate until the adapters move out.
- `ra8_rot`, `ra8_rot_launch`, `ra8_rpc` and `ra8_rpc_tx` carry no import
  edges at all; their transport and boot glue arrives as linked symbols, so
  the compile gate, not the import scan, is what proves them.
| `apps/shared_libs/fw_book` | portable | shared portable application library (`apps/shared_libs/fw_book` -> `apps/shared_libs/fw_book`) |
| `apps/shared_libs/fw_comic` | portable | shared portable application library (`apps/shared_libs/fw_comic` -> `apps/shared_libs/fw_comic`) |
| `apps/shared_libs/fw_compress` | portable | shared portable application library (`apps/shared_libs/fw_compress` -> `apps/shared_libs/fw_compress`) |
| `apps/shared_libs/fw_epub` | portable | shared portable application library (`apps/shared_libs/fw_epub` -> `apps/shared_libs/fw_epub`) |
| `apps/shared_libs/fw_jof` | portable | shared portable application library (`apps/shared_libs/fw_jof` -> `apps/shared_libs/fw_jof`) |
| `apps/shared_libs/fw_longstrip` | portable | shared portable application library (`apps/shared_libs/fw_longstrip` -> `apps/shared_libs/fw_longstrip`) |
| `apps/shared_libs/fw_rabook_compile` | portable | shared portable application library (`apps/shared_libs/fw_rabook_compile` -> `apps/shared_libs/fw_rabook_compile`) |
| `apps/shared_libs/fw_rabook_import` | portable | shared portable application library (`apps/shared_libs/fw_rabook_import` -> `apps/shared_libs/fw_rabook_import`) |
| `apps/shared_libs/fw_reflow` | portable | shared portable application library (`apps/shared_libs/fw_reflow` -> `apps/shared_libs/fw_reflow`) |
| `apps/shared_libs/fw_unarch` | portable | shared portable application library (`apps/shared_libs/fw_unarch` -> `apps/shared_libs/fw_unarch`) |
| `apps/shared_libs/fw_webp` | portable | shared portable application library (`apps/shared_libs/fw_webp` -> `apps/shared_libs/fw_webp`) |
| `apps/shared_libs/fw_deflate` | portable | shared portable application library (`apps/shared_libs/fw_deflate` -> `apps/shared_libs/fw_deflate`) |
| `apps/shared_libs/fw_layout` | portable | shared portable application library (`apps/shared_libs/fw_layout` -> `apps/shared_libs/fw_layout`) |
| `apps/shared_libs/fw_xz` | portable | shared portable application library (`apps/shared_libs/fw_xz` -> `apps/shared_libs/fw_xz`) |
| `apps/shared_libs/fw_zoom` | portable | shared portable application library (`apps/shared_libs/fw_zoom` -> `apps/shared_libs/fw_zoom`) |

## Adding one

A new top-level directory is warranted when the code is a genuinely new library
boundary -- its own symbol namespace, its own ring and world, and a reason no
existing library should absorb it. Hardware-specific code with nothing new
architecturally is a HAL driver: add files under `ra8_hal/`. When you do add
one, tag every file's header per
[`docs/RING_AND_WORLD.md`](../docs/RING_AND_WORLD.md) and give every exported
symbol the `ra8_foo_*` naming. Do not add it to a list in this file, and never
write a running total of libraries anywhere -- both rot the day the next one
lands.
