# libs/core/if -- Hardware-Neutral Interface Seams

Hardware-neutral port contracts that portable `libs/fw_*` packages depend on so
chip-specific (`libs/if_ra8_*`, `libs/core/ra8_io/`) and host (`libs/core/ra8_posix/`,
`libs/core/if_stub/`) adapters remain interchangeable. See
[`libs/README.md`](../README.md) and [`docs/PORTS.md`](../../docs/PORTS.md) for
the full port catalog and build/test conventions.

## Provided Seams (`src/`)

- **Storage & paths:** `fw_if_fs.zig`, `blockdev.zig`, `stream.zig`, `ra8_path.zig`
- **Buses & peripherals:** `fw_if_clock.zig`, `fw_if_dma.zig`, `fw_if_gpio.zig`,
  `fw_if_i2c.zig`, `fw_if_pwm.zig`, `fw_if_rng.zig`, `fw_if_spi.zig`,
  `fw_if_timer.zig`, `fw_if_uart.zig`, `i2c_bus_ops.zig`, `spi_bus_ops.zig`
- **OSAL:** `fw_os.zig` -- portable threads, mutexes, semaphores, millisecond
  clock, 4-level priority band, and optional capability-gated queues
  (`FW_OS_HAS_QUEUE`), without exposing RTOS-specific scheduling internals.

## Filesystem Stack: `fw_if_fs` vs `ra8_io_vfs` vs `fw_fs`

| Layer | Package | Use when |
|---|---|---|
| Portable port (`fw_if_fs`) | `libs/core/if` | Library or app code needs a substitutable file interface (POSIX, RAM fake, or board VFS) and staged-publication transactions (`fw_fs_transaction_*`). |
| Mount table (`ra8_io_vfs`) | `libs/core/ra8_io` | Board composition roots mount named volumes (`sd:`, `ram:`). |
| Filesystem (`fw_fs`) | `libs/core/fw_fs` | Formatting or driving FAT/exFAT directly on a block device. |

[`libs/hal/if_ra8_vfs`](../if_ra8_vfs/README.md) binds a mounted `ra8_io_vfs`
volume into the portable `fw_if_fs` facade.
