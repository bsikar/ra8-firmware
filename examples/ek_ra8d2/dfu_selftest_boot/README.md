# dfu_selftest_boot

USB DFU self-loop, bootable-slot commit.

The HS host (J7) DFU_DNLOADs a bootable Slot-A image into the FS DFU device (J11) and sends a manifest; the device programs and commits the slot header, and the driver confirms Slot A is bootable by CRC.

## Verification

The gate is the app-root `verify.zon`; pass banner on the console: `USB SELFTEST DFU-BOOT COMMIT PASS`.

## Build

`just zig::arm` cross-builds every registered ARM image, including this one (`app.zon`, `src/main.zig`).
