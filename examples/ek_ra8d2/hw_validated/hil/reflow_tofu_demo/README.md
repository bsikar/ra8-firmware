# reflow_tofu_demo

Missing-glyph tofu fallback in the reflow layout engine.

Lays out and renders a chapter containing Kanji, Greek, Cyrillic and math glyphs that the font lacks, and checks the tofu box fallback.

## Verification

The gate is the app-root `hil.conf`; pass banner on the console: `reflow-tofu-demo: pages=1 PASS`.

## Build

`just zig::arm` cross-builds every registered ARM image, including this one (`app.zon`, `src/main.zig`).
