# soc/

The SoC register-data tier (Ring 2 in [`docs/RING_AND_WORLD.md`](../docs/RING_AND_WORLD.md)),
un-fused from the HAL driver library `libs/ra8_hal/`.

## Layout

| Path | What it is |
|---|---|
| `ra8/src/` | Canonical pure-Zig `soc_ra8` register package (`build.zig`, `build.zig.zon`, `src/*.zig`): typed constants, `extern struct` / `extern union` MMIO layouts, and inline MMIO accessors with zero C or libc dependencies. |
| `ra8/inc/ra8_*_regs.h` | Compatibility C register headers pinned by `libs/ra8_soc/tests/parity_test.zig` while C drivers/CMake remain. |
| `ra8/boot/` | Shared RA8 Cortex-M85 boot substrate (`vector_table.zig`, `system_init.zig`, `nmi_exception.zig`, `secure_exception.zig`, `trustzone_init.zig`, `standalone_boot_options.zig`). Consumed as the default boot fallback across RA8D2 and RA8P1 boards unless overridden by an app `src/` copy, a board `BOOT_PROFILE`, or a board `src/boot/` override. |

## Layering

- Register layouts (`libs/ra8_soc/src/`) are SoC silicon facts, separate from CPU-core primitives (`libs/fw_fw_arch_armv8m/`)
  and portable driver logic (`libs/ra8_hal/`).
- Ring 2 register headers carry no TrustZone `{World: ...}` tag: they describe silicon layouts
  used by both Secure and Non-Secure drivers (via `RA8_PERIPH_NS_ALIAS`).
- Shared SoC boot units (`ra8/boot/`) consolidate Cortex-M85 startup, fault trampolines, and
  default TrustZone bring-up common to RA8D2 and RA8P1 so per-board layers carry only board
  pinouts, memory maps, and board-specific boot profiles (such as EK-RA8D2's `ns_usb_handoff`
  and `secure_only`).
