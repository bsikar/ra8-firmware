# fw_arch_armv8m

Armv8-M CPU-core primitives (pure Zig, package `fw_arch_armv8m`):

| Source | What it is |
|---|---|
| `src/scb.zig` | System Control Block helpers (`ra8_scb_*` exports). |
| `src/systick.zig` | SysTick programming (`ra8_systick_*` exports). |
| `src/exception.zig` | Fault capture and decode (`ra8_exception_*` exports). |
| `src/internal/` | Register maps, reload math, and fault decode/record/halt units. |

The retired `arch_*` MUST-contract surface (22 exports with zero callers) was
removed under RA8FW-1885.

```sh
zig build test --build-file libs/fw_arch_armv8m/build.zig
```
