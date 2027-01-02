# Developer IDE Integration

The command line and Just recipes remain authoritative. Checked-in editor
configs select Just/Zig targets dynamically so adding or renaming an app needs
no launch-entry edit. See [`DEBUG.md`](DEBUG.md) for `ra8_probe` (`v0.1.5`), OpenOCD,
SEGGER Ozone, and `ra8-emulator` (`--gdb`, `--debug`, `serve`) details.

## Build Configurations

`build.zig` declares firmware build-type configurations
(`-Dbuild-type=Debug|RelWithDebInfo|Release`) and host test targets:

| Command | Purpose |
|---|---|
| `zig build arm -Dapp=<name> -Dbuild-type=Debug` | RA8 cross-build with debug information (`zig-out/arm/<name>.elf`) |
| `zig build arm -Dapp=<name> -Dbuild-type=RelWithDebInfo` | RA8 cross-build with optimized debug information |
| `zig build arm -Dapp=<name> -Dbuild-type=Release` | Optimized RA8 release cross-build |
| `zig build test` | Native host build-graph and unit tests |

## VS Code

Install the recommendations in `.vscode/extensions.json` and choose one of the
checked-in launch configurations in `.vscode/launch.json`:

- `RA8: local board (ra8_probe)` -- runs `RA8: prepare ra8_probe debug session`
  (builds `zig-out/arm/<app>.elf` and starts `ra8_probe gdb --target ek-ra8d2
  --host 127.0.0.1 --port 2331 --once`) and attaches Cortex-Debug over GDB RSP
  with built-in MRAM/FACI flash loading and Option-Setting/OTP safety fences.
- `RA8: local board (OpenOCD)` -- runs `RA8: build firmware app (zig build arm)`
  and launches Cortex-Debug against `zig-out/arm/<app>.elf` on a locally
  attached board using `scripts/dev/openocd/ek-ra8d2.cfg`.
- `RA8: firmware in emulator (debug emulator host)` -- runs
  `RA8: prepare emulator session` (builds the firmware app and resolves the
  emulator pinned in `tools/eil_harness/build.zig.zon` for `zig build eil`), then debugs the emulator host
  process with CodeLLDB (attach `gdb-multiarch` or `arm-none-eabi-gdb` to `--gdb <port>` to debug
  guest firmware symbols).

## CLion

CLion consumes the same Just/Zig recipes without committing user-local
`.idea/workspace.xml` or `.run` files. Use `zig build test` for native host
tests/tools, or `zig build arm -Dapp=<name> -Dbuild-type=Debug` with an
Embedded GDB Server entry pointing at `ra8_probe gdb --target ek-ra8d2 --host
127.0.0.1 --port 2331 --once` and `zig-out/arm/<name>.elf` for local boards
(or `scripts/dev/openocd/ek-ra8d2.cfg` for OpenOCD).

Remote HIL bench debugging runs in external lab automation rather than
checked-in IDE launch configs (`hil::remote_gdb` is retired).
