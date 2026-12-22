# ra8-firmware architecture

How the firmware is put together, from reset vector to `main()`.

## Layers

```mermaid
graph TD
    APP["application main()<br/>an examples/ app or an apps/ product"]
    DRV["peripheral drivers<br/>libs/ra8_hal/src/ -- one per on-chip peripheral<br/>(timers, serial, analog, storage, graphics, DMA, ...)"]
    REG["SoC register module (ra8_regs)<br/>libs/ra8_hal/src/regs/*.zig -- hand-written from the HUM"]
    CORE["fw_core<br/>err, check, log, time, pin validator, register guards,<br/>error handler, exception, infrastructure"]
    BOOT["boot<br/>libs/ra8_hal/src/boot/ + libs/ra8_board_*/ld/"]
    HW["Renesas R7KA8D2KFLCAC"]

    APP --> DRV
    DRV --> REG
    DRV --> CORE
    REG --> HW
    BOOT --> HW
```

`fw_core` has no hardware dependencies and compiles on host and target with the
same flags. `ra8_hal` is the only layer that dereferences a peripheral address.
A driver builds on `libs/ra8_hal/src/regs/` (`ra8_regs`) register definitions plus `fw_core`'s utilities -- error codes, the
pin validator, logging, IRQ-masked critical sections.

## How it runs

The layer diagram above is the dependency stack. This is the same firmware seen as a
running system -- two cores, two TrustZone worlds, a companion radio, and the four
boundary mechanisms that carry traffic between them.

<img src="diagrams/system_map.svg" alt="RA8 system map: cores, TrustZone worlds, the mailbox, the ESP32-C6 over SPI, and the three apps/ source categories" width="100%">

## Where code lives

```
examples/ek_ra8d2/<tier>/.../<app>/ one RA8D2 example per directory
apps/board/stand_alone/<product>/ a proving product, structured as its own repo
  apps/board/stand_alone/<product>/src/main.zig application entry
  apps/board/stand_alone/<product>/src/*.zig    app-private implementations
  app.zon                          declarative firmware manifest
  linker_script.ld                 optional app-local memory-map override
  README.md, configs, assets       non-source artifacts stay at the unit root

libs/ra8_hal/                           RA8 HAL drivers, SoC register module (`ra8_regs`), external chip defs, and boot substrate
  libs/ra8_hal/src/regs/*.zig
  libs/ra8_hal/src/ext/{fuelgauge_max17048,touch_gt911}.zig
  libs/ra8_hal/src/boot/{vector_table,system_init,nmi_exception,secure_exception,trustzone_init}.zig

libs/fw_arch_armv8m/                       Armv8-M CPU architecture primitives (SCB, SysTick, exceptions)
libs/ra8_posix/                         host-side POSIX stream and filesystem adapters

libs/ra8_board_<board>/            board-specific boot profiles and linker scripts
  libs/ra8_board_<board>/src/boot/<profile>/   optional board boot profiles
  libs/ra8_board_<board>/ld/linker_script.ld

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

The root Zig build graph (`build.zig` + `tests/zig_build_graph/`) discovers every app
through its `app.zon` manifest (and `scripts/dev/ra8_apps.py`). All cross-build
wiring lives in `tests/zig_build_graph/`, so the per-app manifest only declares metadata and dependencies:

```zon
.{
    .name = "blink",
    .stack_bytes = 2200,
    .description = "Bare-metal blink firmware for RA8D2",
}
```

First-party Zig packages live strictly in-tree under `libs/` and `apps/shared_libs/`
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
    RST["Reset_Handler<br/>libs/ra8_hal/src/boot/vector_table.zig"]
    SI["SystemInit -- libs/ra8_hal/src/boot/system_init.zig<br/>disable IRQ, VTOR to g_ra8_vector_table_start,<br/>CPACR CP10/CP11 (FPU), FPCCR LSPEN + ASPEN,<br/>ICIALLU + CCR.IC, CCR.DC, CCR.BP,<br/>NVIC priority grouping = 4 preempt bits"]
    CPY["copy .data from its MRAM load address to SRAM, zero .bss"]
    MAIN["main()<br/>ra8_infrastructure_init -- log backend, pin validator<br/>ra8_cgc_init -- PLL to CPUCLK0 at ~1 GHz<br/>ra8_time_init -- SysTick at 1 kHz<br/>application loop"]

    RST --> SI --> CPY --> MAIN
```

## Error handling

Internal Zig functions return idiomatic Zig error unions (`fw_core.err.Error!T`),
while cross-unit ABI boundaries return `ra8_err_t` (`libs/fw_core/src/internal/err.zig`),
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
`g_ra8_gpio_pin_interface`, `g_ra8_time_interface_systick` and
`g_ra8_error_sink_log`. A driver that wants to be unit-testable takes them in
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
hard-coding `k_ra8_pclkb_hz` -- the constants in `libs/fw_core/src/` are the
bring-up *targets*, not a promise about the running system.

## Freestanding Runtime & Memory Architecture

Target firmware is fully freestanding (`-ffreestanding -nostdlib`). The project owns its entire startup and runtime environment:

- **Startup & Bootstrap**: The project owns `Reset_Handler`, the vector table, `SystemInit`, cache/MPU setup, `.data` section relocation from MRAM to SRAM, and `.bss` zeroing. Normal newlib C runtime startup (`crt0`, `crtbegin`, `crtend`) is neither used nor linked.
- **Zero-Heap / NASA Power of 10 Rule 3**: No general-purpose heap exists. Target images omit linker symbols `end` and `_end` and declare no `.heap` section. Standard allocators (`malloc`, `calloc`, `realloc`, `free`, `reallocarray`, `strdup`, `asprintf`) are forbidden and unavailable on the target. Any accidental call fails at link time with an unresolved reference.
- **Approved Allocation Models**: Bounded, deterministic allocation is permitted through ThreadX byte pools (`TX_BYTE_POOL`), ThreadX block pools (`TX_BLOCK_POOL`), NetX packet pools, caller-owned arenas, and bounded static workspaces.
- **Freestanding Runtime Primitives**: The compiler-required ABI primitives (`memset`, `memcpy`, `memmove`, `memcmp`, `memchr`, string helpers, and `abs`) are implemented directly in pure Zig in `libs/fw_core/src/freestanding.zig` and `libs/fw_core/src/freestanding_api.zig` without libc. Compiler-emitted calls to `memset` and `memcpy` resolve strictly to project-owned objects.
- **External Library Policy**:
  - `newlib` and `newlib-nano` (`libg_nano.a`, `libc_nano.a`, `libc.a`): forbidden in target firmware.
  - `libnosys` (`libnosys.a`, including its unbounded bump-`sbrk`): forbidden.
  - `libgcc` (`libgcc.a`): approved compiler runtime support (`__aeabi_*` division and floating-point helpers).
  - `libm` (`libm.a`): approved compiler math runtime (transcendental functions), explicitly gated to the 26-member allowlist in `_allowed_libm_members()` of `check_freestanding_runtime.py` to prevent introduction of `malloc`/`stdio`.
  - First-party archives (`libthreadx.a`, `libthreadx_ns.a`, `libra8_shared_ek_ra8d2.a`): approved project-domain build products, gated by `_allowed_project_archives()`.
  - Any other live archive member fails closed: trust is never inferred from toolchain path substrings. Extracted-but-discarded and LOAD-only mentions are not live and do not fail.
- **Invariants & Assertions**:
  - `comptime` assertions (`if (!cond) @compileError(...)`): compile-time invariants.
  - `ra8_fatal_error(...)`: runtime unrecoverable invariant halt (logs via `ra8_log`, masks IRQs, `BKPT #0`, and parks).
  - Standard C `<assert.h>` / libc `assert(...)` is forbidden in target code.
- **Enforcement & Gating**:
  - Source checks alone are insufficient; post-link binary and ELF/map verification is mandatory.
  - `scripts/checks/check_freestanding_runtime.py` verifies target ELFs and map files for zero newlib/libnosys members, absence of heap anchors, absence of `.heap` sections, reviewed runtime ABI allowlists, and proper symbol provider resolution.
