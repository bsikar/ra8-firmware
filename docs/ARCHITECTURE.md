# ra8-firmware architecture

How the firmware is put together, from reset vector to `main()`.

## Layers

<img src="diagrams/repo_architecture.svg" alt="Layered Zig workspace map: portable libs/{core,os,codecs,net,security}/ packages, hardware-neutral libs/core/if seams, silicon/board libs/{hal,drivers,boards}/ drivers, and examples/ consumers" width="100%">

`fw_core` has no hardware dependencies and compiles on host and target with the
same flags. `ra8_hal` is the only layer that dereferences a peripheral address.
A driver builds on `libs/hal/ra8_hal/src/regs/` (`ra8_regs`) register definitions plus `fw_core`'s utilities -- error codes, the
pin validator, logging, IRQ-masked critical sections.

## How it runs

The layer diagram above is the dependency stack. This is the same firmware seen as a
running system -- two cores, two TrustZone worlds, a companion radio, and the four
boundary mechanisms that carry traffic between them.

<img src="diagrams/system_map.svg" alt="RA8 system map: cores, TrustZone worlds, the mailbox, the ESP32-C6 over SPI, and the domain-grouped libs/, flattened examples/, and tools/ source layout" width="100%">

## Where code lives

```
examples/ek_ra8d2/<app>/         one RA8D2 example per directory
examples/<board>/<app>/          board application or proving example
  examples/<board>/<app>/src/main.zig           application entry
  examples/<board>/<app>/src/*.zig              app-private implementations
  app.zon                          declarative firmware manifest
  linker_script.ld                 optional app-local memory-map override
  README.md, configs, assets       non-source artifacts stay at the unit root

libs/hal/ra8_hal/                           RA8 SoC HAL drivers, SoC register module (`ra8_regs`), and boot substrate
  libs/hal/ra8_hal/src/regs/*.zig
  libs/hal/ra8_hal/src/boot/{vector_table,system_init,nmi_exception,secure_exception,trustzone_init}.zig
libs/drivers/ra8_ext_ic/                    Off-chip IC register maps & board helpers (MAX17048, GT911, IT8951, OV5640, BLE HCI, SD card, external Ethernet PHYs)
libs/drivers/fw_drv_ext/                    Portable off-chip IC drivers (alongside domain-specific `libs/drivers/fw_drv_*` packages)

libs/core/fw_arch_armv8m/                       Armv8-M CPU architecture primitives (SCB, SysTick, exceptions)
libs/core/ra8_posix/                         host-side POSIX stream and filesystem adapters

libs/boards/ra8_board_<board>/     board-specific boot profiles and linker scripts
  libs/boards/ra8_board_<board>/src/boot/<profile>/ optional board boot profiles
  libs/boards/ra8_board_<board>/ld/linker_script.ld

libs/                         the standard library -- see libs/README.md
```

Bare-metal has no `crt0.o` shipped by the toolchain, so the board layer *is*
`crt0.o`: it provides the vector table pinned to MRAM, the `.data` copy and
`.bss` zero, and a `SystemInit()` that has already set VTOR, the FPU enables and
NVIC priority grouping by the time `main()` runs. That is why an app is usually
one file. Dropping a same-named boot file into the app's `src/` directory
overrides the board copy for that app alone; an app-root `linker_script.ld`
overrides the default memory map. Divergent startup is supported, but is not
the default.

### The build

The root Zig build graph (`build.zig` + `build/`) discovers every app
through its `app.zon` manifest (indexed by `tools/ra8_dev` via `scripts/dev/ra8_dev.sh`). All cross-build
wiring lives in `build/`, so the per-app manifest only declares metadata and dependencies:

```zon
.{
    .name = "blink",
    .stack_bytes = 2200,
    .description = "Bare-metal blink firmware for RA8D2",
}
```

Zig packages live strictly in-tree under `libs/<domain>/`
in `bsikar/ra8-firmware` and are wired via `build.zig.zon` and direct `@import`s.
`cross_image.zig` links the selected app's sources, the boot files, and the linker script
(the app-local copy if present, else the board's) and the `ra8_*` libraries,
`fw_secure_app` among them. Its remaining options -- which board, which extra
libraries, whether the app skips the NSC layer -- are documented in that
file's header.
Adding an app is dropping the directory in; the next `just build_all` finds it.

## Boot

```mermaid
graph TD
    RST["Reset_Handler<br/>libs/hal/ra8_hal/src/boot/vector_table.zig"]
    SI["SystemInit -- libs/hal/ra8_hal/src/boot/system_init.zig<br/>disable IRQ, VTOR to g_ra8_vector_table_start,<br/>CPACR CP10/CP11 (FPU), FPCCR LSPEN + ASPEN,<br/>ICIALLU + CCR.IC, CCR.DC, CCR.BP,<br/>NVIC priority grouping = 4 preempt bits"]
    CPY["copy .data from its MRAM load address to SRAM, zero .bss"]
    MAIN["main()<br/>ra8_infrastructure_init -- log backend, pin validator<br/>ra8_cgc_init -- PLL to CPUCLK0 at ~1 GHz<br/>ra8_time_init -- SysTick at 1 kHz<br/>application loop"]

    RST --> SI --> CPY --> MAIN
```

## Error handling

Internal Zig functions return idiomatic Zig error unions (`fw_core.err.Error!T`),
while cross-unit ABI boundaries return `ra8_err_t` (`libs/core/fw_core/src/internal/err.zig`),
where `k_ra8_ok` means the post-conditions hold and any other `k_ra8_err_*` is
the caller's to handle. Invariants use `comptime` checks for compile-time facts
and `ra8_fatal_error()` for unrecoverable runtime faults.

A fault that makes the system unsafe goes to `ra8_fatal_error()`, which masks
interrupts, logs, `BKPT #0`s to stop an attached debugger, and spins in `WFI`.
CPU exceptions go further: each of the four synchronous faults has a naked
trampoline that captures the stacked exception frame and exception number and
forwards to `ra8_exception_report()` for a full SCB dump.

## Dependency injection

`fw_core` defines the vtables a driver injects through --
`ra8_pin_interface_t`, `ra8_time_interface_t` and `ra8_error_interface_t`,
with production instances
`default_pin_interface` (`libs/hal/ra8_hal/src/direct/gpio.zig`), SysTick time
interfaces, and `ErrorSink` (`libs/core/fw_core/src/di.zig`). A driver that wants to be unit-testable takes them in
its `init()` config and calls through the vtable rather than reaching for a
global; tests plug in mocks that record every call.

## Clock tree after `ra8_cgc_init()`

The 24 MHz main crystal feeds PLL1 (integer multiply only -- the PLLCCR2
fractional path is unimplemented) to give CPUCLK0 at ~1 GHz for the Cortex-M85,
and from there:

| Divider | Clock | Rate |
|---|---|---|
| /4 | ICLK, PCKD, PCKE, MRICLK | 250 MHz |
| /8 | PCKA, PCKC, FCLK, BCLK | 125 MHz |
| /16 | PCKB | 62.5 MHz |

Drivers read the live value from `ra8_cgc_get_clock_hz()` rather than
hard-coding `k_ra8_pclkb_hz` -- the constants in `libs/core/fw_core/src/` are the
bring-up *targets*, not a promise about the running system.

## Freestanding Runtime & Memory Architecture

Target firmware is fully freestanding (`-ffreestanding -nostdlib`). The project owns its entire startup and runtime environment:

- **Startup & Bootstrap**: The project owns `Reset_Handler`, the vector table, `SystemInit`, cache/MPU setup, `.data` section relocation from MRAM to SRAM, and `.bss` zeroing. Normal newlib C runtime startup (`crt0`, `crtbegin`, `crtend`) is neither used nor linked.
- **Zero-Heap / NASA Power of 10 Rule 3**: No general-purpose heap exists. Target images omit linker symbols `end` and `_end` and declare no `.heap` section. Standard allocators (`malloc`, `calloc`, `realloc`, `free`, `reallocarray`, `strdup`, `asprintf`) are forbidden and unavailable on the target. Any accidental call fails at link time with an unresolved reference.
- **Approved Allocation Models**: Bounded, deterministic allocation is permitted through `fw_rtos` fixed pools, `fw_mem` caller-owned arenas/slabs, and bounded static workspaces.
- **Freestanding Runtime Primitives**: The compiler-required ABI primitives (`memset`, `memcpy`, `memmove`, `memcmp`) are implemented directly in Zig in `libs/core/fw_core/src/freestanding.zig` and `libs/core/fw_core/src/internal/freestanding/mem.zig` without libc. Compiler-emitted calls to `memset` and `memcpy` resolve strictly to project-owned objects.
- **External Library Policy**:
  - `newlib`, `newlib-nano`, `libnosys`, `libgcc`, and `libm` (`libg_nano.a`, `libc_nano.a`, `libc.a`, `libnosys.a`, `libgcc.a`, `libm.a`): forbidden and unlinked in target firmware (legacy GCC/libc/libm runtime dependencies are purged).
  - Zig `compiler_rt` archives (`libcompiler_rt_cortex_m85.a`, `libcompiler_rt_cortex_m33.a`, gated by `_allowed_compiler_archives()` in `scripts/checks/check_freestanding_runtime.py`): approved compiler runtime support (`__aeabi_*` division and floating-point helpers).
  - project archives (gated by `_allowed_project_archives()` in `scripts/checks/check_freestanding_runtime.py`).
  - Any other live archive member fails closed: trust is never inferred from toolchain path substrings. Extracted-but-discarded and LOAD-only mentions are not live and do not fail.
- **Invariants & Assertions**:
  - `comptime` assertions (`if (!cond) @compileError(...)`): compile-time invariants.
  - `ra8_fatal_error(...)`: runtime unrecoverable invariant halt (logs via `ra8_log`, masks IRQs, `BKPT #0`, and parks).
  - Standard C `<assert.h>` / libc `assert(...)` is forbidden in target code.
- **Enforcement & Gating**:
  - Source checks alone are insufficient; post-link binary and ELF/map verification is mandatory.
  - `scripts/checks/check_freestanding_runtime.py` verifies target ELFs and map files for zero newlib/libnosys members, absence of heap anchors, absence of `.heap` sections, reviewed runtime ABI allowlists, and proper symbol provider resolution.
