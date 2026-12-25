# Port and Interface Catalog

A **port** in this tree is a hardware-neutral seam under `libs/core/if/` that
portable `libs/fw_*` libraries depend on, backed by one or more chip-specific
or host adapters (`libs/if_ra8_*`, `libs/boards/fw_board_rp2350/`, `libs/boards/fw_board_rv32_virt/`,
`libs/core/ra8_io/`, `libs/core/ra8_posix/`).

<img src="diagrams/io_fabric.svg" alt="I/O fabric coupling map: ra8_io, libs/core/if seams, fw_fs, and storage/bus adapters" width="100%">

## The shape of a port

The pattern converged on in `libs/core/if/` and `libs/core/ra8_io/` uses three cleanly
separated pieces. A port adopts the pieces it needs:

**(a) The interface / facade.** A caller-allocated handle binding an operations
table to a context pointer (no heap; backend state is owned by the caller).
Reference: `libs/core/ra8_io/src/` SPI/I2C/blockdev/stream facades and
`libs/core/if/src/facade.zig`.

**(b) The narrow ops struct.** A small function-pointer table a Ring-3 driver
stores by value and receives via dependency injection, so the driver never names
a concrete peripheral. Reference: `libs/core/if/src/spi_bus_ops.zig`,
`libs/core/if/src/i2c_bus_ops.zig`.

**(c) The `_as_ops()` bridge.** Fills (b) from a bound (a), preserving ring
ordering.

Which pieces a port earns:

| Situation | Earns |
| --- | --- |
| More than one electrically-equivalent block on one chip (SPI_B vs SCI-SPI) | (a) + (b) + (c) |
| One implementation, many backends (blockdev, display, filesystem) | (a) only |
| A test-DI need with no runtime selection | (b) only |

Rules that hold for every port:

- The neutral interface lives under `libs/core/if/src/` and depends only on
  `libs/core/fw_core/` (or is standalone freestanding Zig).
- Fallible boundary methods return `ra8_err_t` (`u16` error code, or idiomatic
  Zig error unions for pure-Zig internal callers).
- Ports with heterogeneous backends expose `_get_caps()`, returning an immutable
  capability snapshot from a complete binding.
- The board package (`libs/ra8_board_*`, `libs/board_*`) owns pins, clock
  profiles, memory map, and backend selection; the neutral interface does not.
- Ring and World placement follows [`docs/RING_AND_WORLD.md`](RING_AND_WORLD.md):
  neutral interfaces are Ring 2, chip/board adapters (`libs/if_ra8_*`,
  `libs/board_*`) are Ring 3.

## Pure-Zig interface inventory

All neutral interfaces and chip/host adapters are implemented in pure Zig (0
`.c`/`.h` files; legacy `port/` directories have been consolidated under
`libs/`):

| Interface | Neutral package (`libs/core/if/src/`) | Chip / board / host adapters |
| --- | --- | --- |
| OSAL (`fw_os`) | `fw_os.zig` | `libs/os/fw_rtos/`, host stubs (`libs/core/if_stub/`) |
| Clock / CGC | `internal/clock.zig`, `fw_if_clock.zig` | `libs/hal/if_ra8_cgc/` |
| DMA | `internal/dma.zig`, `fw_if_dma.zig` | _none (unwired adapter retired)_ |
| Filesystem / VFS | `fw_if_fs.zig`, `internal/path.zig` | `libs/hal/if_ra8_vfs/`, `libs/core/ra8_posix/` |
| GPIO | `internal/gpio.zig`, `fw_if_gpio.zig` | `libs/boards/fw_board_rp2350/src/if_gpio.zig` |
| I2C | `internal/i2c.zig`, `i2c_bus_ops.zig`, `fw_if_i2c.zig` | `libs/core/ra8_io/`, `libs/boards/fw_board_rp2350/src/if_i2c.zig` |
| PWM | `internal/pwm.zig`, `fw_if_pwm.zig` | `libs/hal/if_ra8_gpt/` |
| RNG | `internal/rng.zig`, `fw_if_rng.zig` | _none (unwired adapter retired)_ |
| SPI | `internal/spi.zig`, `spi_bus_ops.zig`, `fw_if_spi.zig` | `libs/core/ra8_io/`, `libs/boards/fw_board_rp2350/src/if_spi.zig` |
| Timer | `internal/timer.zig`, `fw_if_timer.zig` | `libs/hal/if_ra8_gpt/` |
| UART / stream | `internal/uart.zig`, `stream.zig`, `fw_if_uart.zig` | `libs/core/ra8_io/`, `libs/core/ra8_posix/`, `libs/boards/fw_board_rp2350/src/if_uart.zig`, `libs/boards/fw_board_rv32_virt/src/uart16550.zig` |
| Blockdev / Flash | `blockdev.zig` | `libs/core/ra8_io/`, `libs/drivers/ra8_sdmmc_spi/`, `libs/drivers/ra8_wear_level/`, `libs/boards/fw_board_rp2350/src/if_flash.zig` |
| Display / framebuffer | `libs/drivers/ra8_display_pal/` | GLCDC parallel RGB, e-paper, MIPI DSI backends |
| Networking / USB / BLE | `libs/net/ra8_net_pal/`, `libs/drivers/ra8_usb_pal/`, `libs/net/ra8_ble_host/` | `libs/net/ra8_tcpip/`, `libs/drivers/ra8_usb_core/`, `libs/net/fw_c6link/` |
| Crypto | `libs/security/fw_crypto/` | Pure-Zig PSA Crypto / `libs/security/fw_tls/` / `libs/security/fw_secure_app/` |

## Non-Renesas multi-arch reference board packages

To prove hardware neutrality beyond Renesas RA8, two freestanding reference
board packages live under `libs/board_*` with zero `ra8_*` dependencies and
zero C sources:

| Board package | Target triple / CPU | Startup & scheduling | Neutral `libs/core/if` adapters | Demo ELF |
| --- | --- | --- | --- | --- |
| `libs/boards/fw_board_rp2350/` | `thumb-freestanding-eabihf` (`-mcpu=cortex_m33`, Armv8-M) | Vector table + Picobin `IMAGE_DEF`, SysTick + `PendSV`/`SVC` context switch (`PSPLIM`), PMSAv8 8-region MPU, `ld/rp2350.ld` | `if_gpio` (SIO/IO_BANK0/PADS_BANK0), `if_uart` (PL011 + stream), `if_spi` (PL022 + `BusOps`), `if_i2c` (DW_apb_i2c + `BusOps`), `if_flash` (QMI XIP `blockdev`) | `zig-out/bin/rp2350_demo.elf` |
| `libs/boards/fw_board_rv32_virt/` | `riscv32-freestanding-none` (`generic_rv32+m+c`, RV32IMC) | `.text.init` `_start` at `0x80000000`, M-mode `mtvec` direct trap handler saving 31 GP regs + CSRs, CLINT 64-bit split-word timer, preemptive + `ecall` context switcher, `ld/virt_rv32.ld` | `uart16550` (NS16550A + `fw_if_api.uart` + `fw_if.stream`) | `zig-out/bin/rv32_virt_demo.elf` |

## Portability audit & multi-arch smoke gates

Two scripts enforce portability across the repository:

1. **`scripts/checks/check_portability_gate.py`** (RA8FW-1827):
   - Scans all portable packages (`libs/fw_*`, `libs/core/if`, `libs/core/if_stub`) and
     non-Renesas boards (`libs/board_*`) for Renesas/RA8 package dependencies,
     `@import("ra8_*")`, C interop (`@import("c")`, `@cImport`), and hardcoded
     RA8 silicon/board addresses in production `src/`.
   - Uses a strictly shrinking `KNOWN_BASELINE_FINDINGS` baseline for the 4
     pre-existing `libs/fw_*` packages that still carry legacy RA8/Armv8-M
     defaults (`fw_core` -> `fw_arch_armv8m` fault record, `fw_npu` RA8P1 default
     MMIO base `0x4014_0000`, `fw_rpc` RA8D2 IPC/shared SRAM bases, `fw_rtos`
     EK-RA8D2 shared SRAM / TZ preset constants). Any new violation or stale
     baseline entry fails the gate immediately.
   - Run `python3 scripts/checks/check_portability_gate.py --audit` to view the
     full audit table, or `--strict` to fail on any remaining baseline item.

2. **`scripts/checks/check_multiarch_ports.sh`** (RA8FW-1832):
   - Runs `check_portability_gate.py`, `zig fmt --check`, `check_file_size.py`,
     host `zig build test -j1`, freestanding cross-compilation (`zig build demo -j1`)
     for both `fw_board_rp2350` and `fw_board_rv32_virt`, ELF32 header verification,
     and a `qemu-system-riscv32` boot smoke test (pass `--require-qemu` to fail when QEMU is absent; runnable via `just checks::multiarch-ports`).
   - Note: wiring `check_multiarch_ports.sh` into `.github/workflows/*` requires
     a workflow-scoped GitHub token and is tracked separately.

## Acceptance criteria, per port

A port is complete when:

1. Its neutral Zig module exists under `libs/core/if/src/` and depends only on
   `libs/core/fw_core/` (or is standalone freestanding Zig).
2. At least one chip adapter (`libs/if_ra8_*`, `libs/board_*`) and/or host
   adapter (`libs/core/ra8_posix/`, `libs/core/if_stub/`) implements it.
3. Heterogeneous backends expose `_get_caps()`.
4. Board packages (`libs/ra8_board_*`, `libs/board_*`) own pin maps, clock
   profiles, memory maps, and backend wiring.
5. Unit tests live inline starting at the first column-0 `test` block (or in
   `tests/` for multi-module/fixture suites) and pass under `zig build test`.

## Step-by-step guide: bringing up a new MCU family

Use `libs/boards/fw_board_rp2350/` (Armv8-M) or `libs/boards/fw_board_rv32_virt/` (RISC-V RV32IMC)
as a template when porting this firmware stack to a new microcontroller family.

### Step 1: Verify architecture & neutral interface prerequisites

- Confirm Zig supports the freestanding target triple (e.g.
  `thumb-freestanding-eabihf`, `riscv32-freestanding-none`,
  `aarch64-freestanding-none`) with `zig targets`.
- Identify which neutral seams from `libs/core/if/src/fw_if_api.zig` and
  `libs/core/if/src/facade.zig` your board needs first. At minimum for bring-up:
  - `fw_if_api.uart` + `fw_if.stream` (boot console)
  - `fw_if_api.gpio` (LED / reset / chip-select lines)
  - `fw_if_api.spi` + `fw_if.spi_bus_ops` and `fw_if_api.i2c` + `fw_if.i2c_bus_ops` (off-chip peripherals)
  - `fw_if.blockdev` (on-chip or QSPI flash partition)
- Never copy or import anything from `libs/ra8_*` or `libs/if_ra8_*`.

### Step 2: Create the board package skeleton (`libs/board_<mcu>/`)

Create a pure-Zig package with zero `.c`/`.h` files and zero `*_abi.zig` /
`*_shim.zig` wrappers:

```text
libs/board_<mcu>/
  build.zig          # exposes board_<mcu> module, `test`, and freestanding `demo`
  build.zig.zon      # depends ONLY on `../if` (no `ra8_*` deps)
  ld/<mcu>.ld        # flash/SRAM MEMORY regions, vector/entry section, stack bounds
  src/
    root.zig         # re-exports board submodules + `test` discovery block
    startup.zig      # vector table or `_start`, `.data` copy, `.bss` zero
    context_switch.zig # timer tick + PendSV/trap context switch + Scheduler
    mpu.zig          # (optional) MPU/PMP region encoder & W^X validator
    if_*.zig         # minimal HAL adapters binding to `fw_if_api` / `fw_if`
    demo_main.zig    # bootable freestanding demo exercising startup + HALs
```

Keep every `.zig` file <= 1000 lines above its first column-0 `test` block,
with no top-level `pub` declarations below that block.

### Step 3: Implement startup, linker script, and trap / context switch

1. **Linker script (`ld/<mcu>.ld`):**
   - Place the hardware reset vector table (Arm Cortex-M `.vector_table`) or
     boot entry (RISC-V `.text.init` at RAM/flash reset PC) at the exact boot
     origin with required alignment (e.g. 256-byte VTOR alignment on Cortex-M,
     4-byte `mtvec` alignment on RISC-V).
   - Export `__data_load`, `__data_start`, `__data_end`, `__bss_start`,
     `__bss_end`, and `__stack_top` (8-byte aligned on Arm, 16-byte aligned on
     RISC-V), plus an `ASSERT` catching `.bss`/stack collisions at link time.
2. **Startup (`src/startup.zig` or `src/trap.zig`):**
   - Gate all target-specific inline assembly (`asm volatile`) and raw MMIO
     reads/writes behind a comptime target predicate (e.g.
     `builtin.target.cpu.arch == .riscv32 and builtin.target.os.tag == .freestanding`).
   - Keep `.data`/`.bss` initialization helpers, vector/frame layout assertions,
     and `mcause`/fault decoders pure Zig so host `zig test` exercises them.
3. **Timer & context switching (`src/context_switch.zig`):**
   - Implement tick reload math (e.g. SysTick `SYST_RVR` or RISC-V CLINT
     split-word 64-bit `mtime`/`mtimecmp`), initial task frame construction, and
     a static zero-heap round-robin `Scheduler`.
   - Test frame alignment, initial status registers (`xPSR.T` on Arm,
     `mstatus.MPP | MPIE` on RISC-V), cooperative yield, and timer preemption
     on the host before touching silicon or QEMU.
4. **Memory protection (`src/mpu.zig` or PMP):**
   - Enforce W^X (no writable + executable regions), hardware alignment, and
     non-overlap in a pure validation function before programming registers.

### Step 4: Implement minimal `libs/core/if` HAL adapters

For each peripheral (`if_gpio`, `if_uart`, `if_spi`, `if_i2c`, `if_flash`):

1. Put register addresses, clock/baud/timing calculations, and register-field
   encoders in pure functions at the top of the file.
2. Store controller state in a caller-owned `Controller` struct (zero heap)
   with a `hardware_mmio: bool` switch that defaults to `true` only on the
   freestanding target and falls back to shadow registers/buffers on the host.
3. Expose `bind(&self, out: *fw_if_api.<dev>.<Handle>)` (and `asBusOps()` /
   `asStream()` / `asBlockdev()` where applicable) backed by a `const vtable`
   with `callconv(.c)` callbacks matching `libs/core/if/src/internal/*.zig`.
4. Validate pin/instance bounds (`err_not_found`), unconfigured state
   (`err_invalid_state`), and invalid configs (`err_invalid_arg`) through the
   neutral `fw_if_api` facade inside inline `test` blocks at the bottom of the file.

### Step 5: Wire a bootable demo ELF in `build.zig`

- Add a `test` step running host unit tests on `src/root.zig`.
- Add a `demo` step resolving the explicit freestanding target (`cpu_arch`,
  `os_tag = .freestanding`, `abi`, `cpu_model`, `cpu_features_add`), attaching
  `ld/<mcu>.ld` via `demo_elf.setLinkerScript(...)`, setting
  `demo_elf.entry = .{ .symbol_name = ... }`, and enabling
  `link_gc_sections`, `link_function_sections`, and `link_data_sections`.

### Step 6: Run verification gates & register in smoke script

Before opening a PR, verify all gates pass with zero warnings:

```bash
python3 scripts/checks/check_portability_gate.py --selftest
python3 scripts/checks/check_portability_gate.py
zig fmt --check libs/board_<mcu>
python3 scripts/checks/check_file_size.py libs/board_<mcu>
(cd libs/board_<mcu> && zig build test -j1 && zig build demo -j1)
bash scripts/checks/check_multiarch_ports.sh
```

Finally, add your new board package to `scripts/checks/check_multiarch_ports.sh`
and update the tables above in `docs/PORTS.md`.
