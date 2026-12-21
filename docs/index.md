# ra8-firmware documentation

Pure-Zig bare-metal firmware for the Renesas RA family (EK-RA8D2, FPB-RA8E1,
FPB-RA4T1, and emulated RA8P1): a hand-written register-level HAL, first-party
RTOS / USB / networking / TLS / graphics / NPU stacks (0 first-party `.c`/`.h`
files), and a host emulator that boots the unmodified firmware ELFs.

This directory holds the in-tree firmware reference: architecture,
toolchain setup, binary format specs, and the third-party inventory.

## API references

| Mount point | Covers | Generator |
| --- | --- | --- |
| `/api/zig/<lib>/` | first-party Zig libraries under `libs/` and `apps/shared_libs/` | `zig build-lib -femit-docs` |

Every first-party library is pure Zig (`libs/ra8_soc`, `libs/fw_arch_armv8m`,
`libs/ra8_posix`, `libs/if*`, `libs/ra8_*`, `libs/fw_*`). Public APIs are
documented inline with Zig doc comments (`//!` module headers and `///`
declarations).

## Where to start

- New to the tree: [Architecture overview](ARCHITECTURE.md), then
  [Modules](MODULES.md) and [Rings and worlds](RING_AND_WORLD.md).
- Setting up a machine: [Toolchain](TOOLCHAIN.md),
  [Python environments](PYTHON_ENVIRONMENTS.md), [IDE setup](IDE.md).
- Touching a board: [Hardware bring-up](HARDWARE_BRINGUP.md) and
  [Debugging](DEBUG.md).
- Changing anything that ships: [Style guide](STYLE_GUIDE.md),
  [Stack usage](STACK_USAGE.md), and [Zig ABI](ZIG_ABI.md).
- Build and reporting helpers: see `just/docs.just`.
