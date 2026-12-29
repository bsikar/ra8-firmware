# Ring and World tagging

Source files in `libs/hal/ra8_hal/`, `libs/drivers/ra8_*_pal/`, `libs/net/ra8_net_pal/`, `libs/security/ra8_nsc/`, and
`libs/security/fw_secure_app/` declare their architectural ring and TrustZone world in
their module doc header (`//!`):

```zig
//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! High-Speed Analog Comparator (ACMPHS) driver.
//! Tag: [Ring 3 / HAL] {World: NS}
```

## `[Ring N / LAYER]` -- architectural ring

The project organises code into numbered rings for **layered architecture**.
Lower ring = closer to the metal; higher ring = consumer of lower-ring services.

| Ring | Layer | Where it lives | What it does |
|---:|---|---|---|
| **A** | Arch | `libs/core/fw_arch_armv8m/` | CPU-architecture primitives: core early init, idle, fault reporting, SCB, SysTick, barriers, atomics, and Armv8-M capability leaves (MPU, cache, SIMD, TrustZone-M). Below Ring 0: the BSP vector table and `SystemInit` build on it. See [`libs/core/fw_arch_armv8m/README.md`](../libs/core/fw_arch_armv8m/README.md). |
| **0** | BSP | `libs/hal/ra8_hal/src/boot/` (shared RA8 Cortex-M85 boot default) + `libs/boards/ra8_board_<board>/ld/linker_script.ld`, with optional board boot profiles (`libs/boards/ra8_board_<board>/src/boot/<profile>/`) and app-local `src/{vector_table,system_init,secure_exception,nmi_exception,trustzone_init}.zig` / linker-script overrides | Vector table, `SystemInit`, linker script, `.data` copy and `.bss` zero. Apps inherit SoC and board defaults unless they explicitly diverge. |
| **1** | Core fundamentals | `libs/core/fw_core/` | Pure-Zig freestanding utilities with no hardware dependencies (error codes, log, time, pin validator, freestanding memory/string primitives). Compiles identically on host and target. |
| **2** | Register layer & neutral interfaces | `libs/hal/ra8_hal/src/regs/*.zig` (SoC registers) and `libs/core/if/src/` (neutral hardware interfaces) | Hand-written register definitions derived from the HUM (`libs/hal/ra8_hal/src/regs/`) and hardware-neutral interface seams (`libs/core/if/`). |
| **3** | HAL drivers | `libs/hal/ra8_hal/src/*.zig` and `libs/hal/if_ra8_*/` | Hardware Abstraction Layer. Programs peripherals via Ring-2 register definitions (`libs/hal/ra8_hal/src/regs/`). |
| **4** | NSC veneers | `libs/security/ra8_nsc/` | TrustZone Non-Secure-Callable veneers. Bridges between `{World: S}` and `{World: NS}` -- the only place where CMSE non-secure entry points are allowed. |
| **5** | Secure app | `libs/security/fw_secure_app/` | Secure-side application code (key vault, secure-boot trust anchor). Sits above the HAL and below the NS-callable veneer surface. |
| **6** | Application | Canonical inventory from `app.zon` manifests via `scripts/dev/ra8_dev.sh apps list --all` (for example, `examples/ek_ra8d2/blink/src/main.zig`), plus test mocks (`tests/mocks/`) | Firmware applications, demos, and host test harnesses. |

Ring A sits below Ring 0 and every ring may depend downward into it. Nothing
crosses upward: `libs/core/fw_arch_armv8m/` must never depend on a board, HAL driver,
or application. Crossing **down** is fine; crossing **up** -- a Ring 3 driver
calling Ring 6 application code -- is a layering violation.

## `{World: X}` -- TrustZone world

**These tags are arch-conditional.** TrustZone-M is Armv8-M specific. On RA8
Cortex-M85/M33 targets, the SAU (Security Attribution Unit) plus peripheral
`xxxSAR` registers partition execution into two **worlds**: Secure (S) and
Non-Secure (NS).

The tag declares the world a module *expects to run in*:

| Tag | Meaning | Where allowed |
|---|---|---|
| `{World: S}` | Runs in the Secure world. Has full access to all peripherals and memory. Cannot be called directly from NS code -- only via NSC veneers. | `libs/hal/ra8_hal/`, `libs/{drivers,net}/ra8_*_pal/` (secure side), `libs/security/fw_secure_app/`, per-app boot overrides (`src/{vector_table,system_init,...}.zig`), secure-side apps. |
| `{World: NS}` | Runs in the Non-Secure world. Reaches into Secure code only through NSC veneers in `libs/security/ra8_nsc/`. | `libs/hal/ra8_hal/` drivers in the NS partition, NS-side apps. |
| `{World: NSC}` | Non-Secure-Callable veneer code. The bridge between worlds. The `.gnu.sgstubs` section lands here at link time. | **Only** under `libs/security/ra8_nsc/`. |
| `{World: MIXED}` | A module whose pure types/constants straddle both worlds. | Shared type/definition modules only, sparingly. |

Three concrete architectural rules:

1. **NSC veneers stay in `libs/security/ra8_nsc/`.** Non-secure-callable gateway stubs
   must not be placed outside `libs/security/ra8_nsc/` (verified by
   `tools/ra8_build_checks` via `src/elf_sg.zig` on linked images).
2. **Ring A / Ring 1 / Ring 2 modules never carry a World tag.** They have no
   world-specific peripheral assumptions and run identically in either world.
3. **Ring 3+ modules document both Ring and World** so reviewers and linker
   partitions agree on security attribution.

## Examples

```zig
//! libs/hal/ra8_hal/src/glcdc.zig
//! Graphics LCD Controller driver
//! Tag: [Ring 3 / HAL] {World: NS}
```

```zig
//! libs/security/fw_secure_app/src/internal/vault.zig
//! Secure-only symmetric key store
//! Tag: [Ring 5 / SECAPP] {World: S}
```

```zig
//! libs/security/ra8_nsc/src/ra8_nsc_key_vault.zig
//! NSC veneer for fw_key_vault_sha256_xor_challenge
//! Tag: [Ring 4 / NSC] {World: NSC}
```

```zig
//! examples/ek_ra8d2/blink/src/main.zig
//! Blink-LED smoke test
//! Tag: [Ring 6 / APP] {World: S}
```

## Security & TrustZone Coupling Map

<img src="diagrams/security_tz.svg" alt="Security and TrustZone coupling map: fw_secure_app, ra8_nsc veneers, secure boot, DFU, and fw_crypto" width="100%">

## Why bother

Explicit ring and world boundaries prevent:

- Referencing a Secure peripheral from an NS-attributed module (SAU fault at
  runtime).
- Placing an NSC veneer outside `libs/security/ra8_nsc/` (missing `SG` gateway stub in
  `.gnu.sgstubs`).
- Pulling Ring-3 HAL dependencies into Ring-1 host-clean code (`libs/core/fw_core/`).
