# fw_arch_armv8m

Armv8-M CPU-core primitives (pure Zig; see [`libs/README.md`](../../README.md) for
build/test conventions):

| Source | Responsibility |
|---|---|
| `src/scb.zig` | System Control Block helpers (`ra8_scb_*` exports). |
| `src/systick.zig` | SysTick programming (`ra8_systick_*` exports). |
| `src/exception.zig` | Fault capture and decode (`ra8_exception_*` exports). |
| `src/internal/` | Register maps, reload math, and fault decode/record/halt units. |
