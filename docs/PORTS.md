# Port and Interface Catalog

A **port** in this tree is a hardware-neutral seam under `libs/if/` that
portable `libs/fw_*` libraries depend on, backed by one or more chip-specific
or host adapters (`libs/if_ra8_*`, `libs/ra8_io/`, `libs/ra8_posix/`).

## The shape of a port

The pattern converged on in `libs/if/` and `libs/ra8_io/` uses three cleanly
separated pieces. A port adopts the pieces it needs:

**(a) The interface / facade.** A caller-allocated handle binding an operations
table to a context pointer (no heap; backend state is owned by the caller).
Reference: `libs/ra8_io/src/` SPI/I2C/blockdev/stream facades and
`libs/if/src/facade.zig`.

**(b) The narrow ops struct.** A small function-pointer table a Ring-3 driver
stores by value and receives via dependency injection, so the driver never names
a concrete peripheral. Reference: `libs/if/src/spi_bus_ops.zig`,
`libs/if/src/i2c_bus_ops.zig`.

**(c) The `_as_ops()` bridge.** Fills (b) from a bound (a), preserving ring
ordering.

Which pieces a port earns:

| Situation | Earns |
| --- | --- |
| More than one electrically-equivalent block on one chip (SPI_B vs SCI-SPI) | (a) + (b) + (c) |
| One implementation, many backends (blockdev, display, filesystem) | (a) only |
| A test-DI need with no runtime selection | (b) only |

Rules that hold for every port:

- The neutral interface lives under `libs/if/src/` and depends only on
  `libs/fw_core/`.
- Fallible boundary methods return `ra8_err_t` (or idiomatic Zig error unions
  for pure-Zig internal callers).
- Ports with heterogeneous backends expose `_get_caps()`, returning an immutable
  capability snapshot from a complete binding.
- The board package (`libs/ra8_board_*`) owns pins, clock profiles, and backend
  selection; the neutral interface does not.
- Ring and World placement follows [`docs/RING_AND_WORLD.md`](RING_AND_WORLD.md):
  neutral interfaces are Ring 2, chip adapters (`libs/if_ra8_*`) are Ring 3.

## Pure-Zig interface inventory

All neutral interfaces and chip/host adapters are implemented in pure Zig (0
`.c`/`.h` files; legacy `port/` directories have been consolidated under
`libs/`):

| Interface | Neutral package (`libs/if/src/`) | Chip / host adapters |
| --- | --- | --- |
| OSAL (`fw_os`) | `fw_os.zig` | `libs/fw_rtos/`, host stubs (`libs/if_stub/`) |
| Clock / CGC | `internal/clock.zig`, `fw_if_clock_abi.zig` | `libs/if_ra8_cgc/` |
| DMA | `internal/dma.zig`, `fw_if_dma_abi.zig` | `libs/if_ra8_dma/` |
| Filesystem / VFS | `fw_if_fs_abi.zig`, `internal/path.zig` | `libs/if_ra8_vfs/`, `libs/ra8_posix/` |
| GPIO | `internal/gpio.zig`, `fw_if_gpio_abi.zig` | `libs/if_ra8_gpio/` |
| I2C | `internal/i2c.zig`, `i2c_bus_ops.zig`, `fw_if_i2c_abi.zig` | `libs/if_ra8_i2c/`, `libs/ra8_io/` |
| PWM | `internal/pwm.zig`, `fw_if_pwm_abi.zig` | `libs/if_ra8_gpt/` |
| RNG | `internal/rng.zig`, `fw_if_rng_abi.zig` | `libs/if_ra8_rng/` |
| SPI | `internal/spi.zig`, `spi_bus_ops.zig`, `fw_if_spi_abi.zig` | `libs/if_ra8_spi/`, `libs/ra8_io/` |
| Timer | `internal/timer.zig`, `fw_if_timer_abi.zig` | `libs/if_ra8_gpt/` |
| UART / stream | `internal/uart.zig`, `stream.zig`, `fw_if_uart_abi.zig` | `libs/if_ra8_uart/`, `libs/ra8_io/`, `libs/ra8_posix/` |
| Blockdev | `blockdev.zig` | `libs/ra8_io/`, `libs/ra8_sdmmc_spi/`, `libs/ra8_levelx/` |
| Display / framebuffer | `libs/ra8_display_pal/` | GLCDC parallel RGB, e-paper, MIPI DSI backends |
| Networking / USB / BLE | `libs/ra8_net_pal/`, `libs/ra8_usb_pal/`, `libs/ra8_ble_host/` | `libs/ra8_tcpip/`, `libs/ra8_usb_core/`, `libs/fw_c6link/` |
| Crypto | `libs/fw_psa_crypto/` | Pure-Zig PSA Crypto / `libs/fw_tls/` / `libs/fw_secure_app/` |

## Acceptance criteria, per port

A port is complete when:

1. Its neutral Zig module exists under `libs/if/src/` and depends only on
   `libs/fw_core/`.
2. At least one chip adapter (`libs/if_ra8_*`) and/or host adapter
   (`libs/ra8_posix/`, `libs/if_stub/`) implements it.
3. Heterogeneous backends expose `_get_caps()`.
4. Board packages (`libs/ra8_board_*`) own pin maps, clock profiles, and
   backend wiring.
5. Unit tests live in `tests/` or inline below the strict column-0
   `// --- tests ---` marker and pass under `zig build test`.
