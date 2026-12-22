# doc_demo

Data Operation Circuit (DOC) hardware vs software check.

Chains seven 16-bit DOC add operations and compares the accumulator against a portable software reference once per second. The J-Link probe checks that `g_doc_match` advances and `g_doc_mismatch` stays 0.

## Verification

The gate is the app-root `hil.conf`; verified through the J-Link memory probe configured in `hil.conf`.

## Build

`just zig::arm` cross-builds every registered ARM image, including this one (`app.zon`, `src/main.zig`).
