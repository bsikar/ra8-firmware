# Developer IDE Integration

The command line and Just recipes remain authoritative. Checked-in editor
configs select Just/Zig targets dynamically so adding or renaming an app needs
no launch-entry edit. See [`DEBUG.md`](DEBUG.md) for J-Link, OpenOCD, and
`ra8-emulator` (`--gdb`, `--debug`, `serve`) details.

## Build Configurations

`build.zig` declares build-type configurations
(`-Dbuild-type=Debug|RelWithDebInfo|Release`):

| Preset | Purpose |
|---|---|
| `ra8d2-debug` | RA8D2 cross-build with debug information |
| `ra8d2-release` | RA8D2 cross-build with optimized debug information |
| `host-debug` | Native host apps and tests with debug information |
| `host-release` | Optimized native host apps and tests |

## VS Code

Install the recommendations in `.vscode/extensions.json` and choose one of the
checked-in launch configurations:

- `RA8: local board (OpenOCD)` -- builds the target, runs the pre-flash guard,
  and launches Cortex-Debug against a locally attached board.
- `RA8: firmware in emulator (debug emulator host)` -- builds firmware and
  emulator, then debugs the emulator host process with CodeLLDB (attach
  `arm-none-eabi-gdb` to `--gdb <port>` to debug guest firmware symbols).
- `RA8: native host target (LLDB)` -- builds and debugs a native host target.

## CLion

CLion consumes the same Just recipes without committing user-local
`.idea/workspace.xml` or `.run` files. Select `host-debug` for native host
tests/tools, or `ra8d2-debug` with an Embedded GDB Server entry pointing at
`scripts/dev/openocd/ek-ra8d2.cfg` and the target ELF for local boards.

Remote HIL bench debugging runs in external lab automation rather than
checked-in IDE launch configs (`hil::remote_gdb` is retired).
