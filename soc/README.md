# soc/

The SoC register-data tier (Ring 2 in [`docs/RING_AND_WORLD.md`](../docs/RING_AND_WORLD.md)),
un-fused from the HAL driver library `libs/ra8_hal/` under RA8FW-300 (child (b) of RA8FW-298).

## Layout

| Path | What it is |
|---|---|
| `ra8/inc/ra8_*_regs.h` | Hand-written RA8D2/RA8P1 peripheral register layouts derived from the Hardware User's Manual (typed enums + inline MMIO accessors, no driver logic). |

## Layering

- Register layouts are SoC silicon facts, separate from CPU-core primitives (`arch/`)
  and portable driver logic (`libs/ra8_hal/`).
- Ring 2 headers carry no TrustZone `{World: ...}` tag: they describe silicon layouts
  used by both Secure and Non-Secure drivers (via `RA8_PERIPH_NS_ALIAS`).
