# dfu_selftest_fs_host

USB DFU self-loop, Config B (FS host to HS device).

One image runs both roles, cabled J7 to J11: the J11 FS host DFU_DNLOADs a pattern that the J7 HS DFU device programs into the inactive MRAM slot, then DFU_UPLOADs and byte-verifies it.

## Verification

The gate is the app-root `verify.zon`; pass banner on the console: `USB SELFTEST DFU CONFIG B PASS`.

## Build

`just zig::arm` cross-builds every registered ARM image, including this one (`app.zon`, `src/main.zig`).
