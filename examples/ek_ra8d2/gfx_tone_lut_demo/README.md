# gfx_tone_lut_demo

Per-panel gray-level tone LUT calibration.

Validates a strictly monotonic 16-knot tone LUT mapping and blue-noise dither quantization.

## Verification

The gate is the app-root `verify.zon`; pass banner on the console: `gfx-tone-lut-demo: lut=strictly_monotonic PASS`.

## Build

`just zig::arm` cross-builds every registered ARM image, including this one (`app.zon`, `src/main.zig`).
