# `ra8_box_pair_zig`

Freestanding pure Zig firmware client of the `ra8_box` Zig C ABI
(`libs/ra8_box/inc/ra8_box.h`), replacing `ra8_box_pair_rs` alongside
`examples/ek_ra8d2/hw_validated/hil/ra8_box_pair_c/`.

## Behavior Contract

Executes every shared error (`13`) and layout (`5`) vector from
`tests/zig_abi_pairs/ra8_box_pair/vectors.json` directly against `libra8_box.a`
(`ra8_box_tree_init`, `ra8_box_add`, `ra8_box_layout`).

- On full pass: sets `g_ra8_box_pair_zig_pass = 1`, prints
  `RA8_BOX_PAIR_ZIG PASS <passed>/<total>` on SCI8 (`115200` 8N1) once per
  second, and toggles LED1.
- On failure: prints `RA8_BOX_PAIR_ZIG FAIL <failed>/<total> <first_id>` on
  SCI8 and halts in `wfi`.

## Building and Verifying

```bash
zig build --build-file examples/ek_ra8d2/hw_validated/hil/ra8_box_pair_zig/build.zig arm-lib
zig build --build-file examples/ek_ra8d2/hw_validated/hil/ra8_box_pair_zig/build.zig test
```
