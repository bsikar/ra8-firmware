# can_classic_loopback

CAN-Classic internal loopback.

Runs CAN-Classic frames through the CAN_FD peripheral internal loopback at 250 kbit/s, one frame per second. The J-Link probe checks that `g_can_match` advances and `g_can_mismatch` stays 0.

## Verification

The gate is the app-root `hil.conf`; verified through the J-Link memory probe configured in `hil.conf`.

## Build

`just zig::arm` cross-builds every registered ARM image, including this one (`app.zon`, `src/main.zig`).
