# ra8-firmware

[![ra8-ci](https://img.shields.io/github/actions/workflow/status/bsikar/ra8-firmware/ci.yml?branch=main&label=ra8-ci)](https://github.com/bsikar/ra8-firmware/actions/workflows/ci.yml)
[![Tests: host suites](https://img.shields.io/badge/Tests-host%20suites-blue)](https://github.com/bsikar/ra8-firmware/actions/workflows/ci.yml)
[![EIL: ra8-emulator](https://img.shields.io/badge/EIL-ra8--emulator-blueviolet)](https://github.com/bsikar/ra8-emulator)
[![HIL: 3 live boards](https://img.shields.io/badge/HIL-3%20live%20boards-success)](https://github.com/bsikar/ra8-firmware/actions/workflows/ci.yml)
![EK-RA8D2 (CM85+CM33)](https://img.shields.io/badge/EK--RA8D2-CM85%2BCM33-informational)
![FPB-RA8E1 (CM85)](https://img.shields.io/badge/FPB--RA8E1-CM85-informational)
![FPB-RA4T1 (CM33)](https://img.shields.io/badge/FPB--RA4T1-CM33-informational)
![RA8P1 (emulated)](https://img.shields.io/badge/RA8P1-emulated-lightgrey)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE.txt)

A bare-metal firmware platform for the Renesas RA family targeting the
**EK-RA8D2** (`R7KA8D2KFLCAC`), **FPB-RA8E1** (`R7FA8E1AFDCFB`), and
**FPB-RA4T1** (`R7FA4T1BB3CFM`) boards alongside the **RA8P1** emulated
target: a hand-written HAL over the chip's register map, ports of the RTOS /
USB / networking / TLS stacks, and a host emulator (`ra8-emulator`) that boots
the real firmware images. All three physical boards are exercised across both
emulation-in-the-loop (EIL) and live hardware-in-the-loop (HIL) in `ra8-ci`.
No Renesas FSP code lives here -- the FSP sources and the Hardware User's
Manual are reference material. Every first-party line under `libs/` and
`port/`, excluding declared third-party dependencies, is written against the
manual.

## Shape of the system

<img src="docs/diagrams/system_map.svg" alt="RA8 system map: the RA8D2 package with its Cortex-M85 split into Secure and Non-Secure worlds, loadable modules above a resident base image that owns the media service, a Cortex-M33 with its own image, a mailbox between the cores, one SPI protobuf RPC to the ESP32-C6, and the three apps/ source categories" width="100%">

Three layers make up the repository: `libs/`, `port/`, and the emulator form
the reusable platform; `examples/` holds per-library demos; and `apps/` holds
standalone reference applications structured as independent consumers that never
share code back into `libs/`. Alongside them sit `tests/` (host unit tests,
never cross-compiled), `tools/`, `scripts/`, `coprocessor/` (ESP32-C6
companion firmware), and `docs/`.

## Running it

```sh
just apps::example::list        # list the firmware examples
just apps::build <app>          # cross-compile one, e.g. just apps::build blink
just apps::emulator::run <app>  # boot it on the emulator, no board
just tests::build               # host unit tests
```

Running `just` prints the grouped target reference derived from the justfiles,
so unlike a static command list it cannot drift. On a fresh clone, install the
repository-local Python environment, hooks, and pinned container image with
`scripts/dev/setup_python.sh`; it requires only Git, Python in the range
declared by `pyproject.toml`, `just`, trusted CA certificates, and a working
Podman, Docker, or nerdctl runtime. Run `just dev_shell` afterward for a
writable shell containing the pinned ARM compiler, host compilers, CMake,
formatters, analyzers, and documentation tools; none are installed into the
host's system Python or package directories.

## The emulator

The emulator lives in its own repository,
[ra8-emulator](https://github.com/bsikar/ra8-emulator), and is pinned here as a
submodule at `tools/ra8_emulator`; `git submodule update --init` checks it out.
It boots the unmodified cross-compiled `.elf` -- the same image that flashes
to a board -- on an emulated Cortex-M over a modelled RA8 peripheral space, and
exposes the GLCDC framebuffer alongside live USB, UART, IRQ, and touch state.
A browser-based workbench UI (`ra8_emulator serve` + `src/interfaces/gui/` in
`tools/ra8_emulator`) provides an interactive debugger; booting, MMIO
reporting, console capture, and frame dumps run headless from the CLI.

Because it runs the real binary through the real bring-up code, it reproduces
firmware bugs a short bench run never reaches. It models hardware *handshakes*
rather than silicon timing, and some peripherals are modelled further than
others, so it complements physical hardware instead of replacing it.

## Hardware

Four board/target profiles live under `libs/ra8_board_*`, with all three
physical boards exercised across both EIL and live HIL in `ra8-ci`:

- **EK-RA8D2** (`R7KA8D2KFLCAC`, `libs/ra8_board_ek_ra8d2`): dual-core
  Cortex-M85 @ 1 GHz + Cortex-M33 @ 250 MHz, 1 MB MRAM, 1.6 MB ECC SRAM,
  64 MB Octo-SPI flash, 64 MB SDRAM, 7.0-inch 1024x600 parallel TFT, OV5640
  camera, and on-board J-Link OB.
- **FPB-RA8E1** (`R7FA8E1AFDCFB`, `libs/ra8_board_fpb_ra8e1`): Cortex-M85
  Fast Prototyping Board with on-board J-Link OB.
- **FPB-RA4T1** (`R7FA4T1BB3CFM`, `libs/ra8_board_fpb_ra4t1`): Cortex-M33
  Fast Prototyping Board with on-board J-Link OB.
- **RA8P1** (`libs/ra8_board_ra8p1`): emulated target exercised via
  `ra8_emulator --device ra8p1`.

Flashing and debugging physical hardware require the SEGGER J-Link tools.

Local probe settings live in a gitignored `.env`; copy `.env.example` and run
`just hil::find_jlink` to detect a connected probe. Run `just hil` to list the
guarded hardware commands.

**Bricked board?** `just hil::dlm_recover_local` asks for confirmation,
mass-erases an EK-RA8D2 cabled to this machine, and returns it to the factory
Device Lifecycle Management (DLM) default (all-Secure, `OEM_PL2`). Run
`just hil::dlm_check_local` first to confirm the probe reaches it without
changing the target.

## CI

Checks in `ra8-ci` ([`.github/workflows/ci.yml`](.github/workflows/ci.yml)) run the same
targets available locally via `just`. See [`DEVELOPMENT.md`](DEVELOPMENT.md)
for both the Linux native workflow and the container setup under `.devcontainer/`.

## Docs

[`docs/README.md`](docs/README.md) indexes the in-tree reference shelf under
[`docs/`](docs/). Start at [`DEVELOPMENT.md`](DEVELOPMENT.md) for a quick guide
to local tooling and CI checks, [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md)
for how the firmware is put together, and
[`docs/STYLE_GUIDE.md`](docs/STYLE_GUIDE.md) for the rules every file is held
to; [`docs/RING_AND_WORLD.md`](docs/RING_AND_WORLD.md) explains the
architectural rings and TrustZone worlds each file is tagged with.
[`CONTRIBUTING.md`](CONTRIBUTING.md) explains how to land a change, and
[`docs/reference/`](docs/reference/) holds the datasheet and the Hardware User's
Manual that every register access in this tree cites.

## License

MIT. See [`LICENSE.txt`](LICENSE.txt).
