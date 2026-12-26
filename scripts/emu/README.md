# Emulator-in-the-Loop (EIL)

EIL runs purely in Zig via `zig build eil` (`build/eil.zig`, `tools/ra8_verify`,
and `tools/eil_harness`), linking `bsikar/ra8-emulator` directly as a Zig
package pinned in `tools/eil_harness/build.zig.zon`.

## Entrypoints

- Full board EIL gate (parity check + manifest export + ARM ELF build + `ra8_eil`):
  - `zig build eil -Dboard=ek-ra8d2`
  - `zig build eil -Dboard=fpb-ra8e1`
  - `zig build eil -Dboard=fpb-ra4t1`
  - `zig build eil -Dboard=ra8p1`
- Scoped app run: `zig build eil -Dboard=ek-ra8d2 -Donly=blink,battery_monitor_demo`
- Reuse prebuilt ELFs: `zig build eil -Dboard=ek-ra8d2 -Dskip-build=true`
- CLI canary build: `zig build --build-file tools/eil_harness/build.zig emu-cli-canary -Dbuild-cli=true`

Per-app verification contracts live in `<app>/verify.zon` (single source of
truth shared by `ra8_eil` and `star-hil`).
