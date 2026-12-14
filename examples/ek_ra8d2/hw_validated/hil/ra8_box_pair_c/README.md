# `ra8_box_pair_c`

Firmware client of the `ra8_box` Zig C ABI (`libs/ra8_box/inc/ra8_box.h`),
alongside `examples/ek_ra8d2/hw_validated/hil/ra8_box_pair_zig/`.

## Behavior Contract

Executes all 18 error and layout vectors against `libra8_box.a` via its C ABI.

- On full pass: prints `RA8_BOX_PAIR_C PASS <passed>/<total>` on SCI8 (`115200`
  8N1) once per second while toggling LED1.
- On failure: prints `RA8_BOX_PAIR_C FAIL <failed>/<total> <first_id>` on SCI8
  and halts in `wfi`.

## Building and Flashing

- Zig build graph: `just zig::arm`
- CMake/Zig app build: `just apps::build ra8_box_pair_c`
- Flash (J-Link): `just apps::hardware::flash ra8_box_pair_c`
