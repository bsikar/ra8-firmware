# reflow_webp_demo

Inline WebP decoding in reflow layout.

Lays out and renders an embedded 96x96 lossless WebP illustration inside reflowed text with zero heap allocation.

## Verification

The gate is the app-root `hil.conf`; pass banner on the console: `reflow-webp-demo: decode=96x96 PASS`.

## Build

`just zig::arm` cross-builds every registered ARM image, including this one (`app.zon`, `src/main.zig`).
