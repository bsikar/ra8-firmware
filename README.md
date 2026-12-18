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

Pure-Zig bare-metal firmware for Renesas RA microcontrollers (**EK-RA8D2**, **FPB-RA8E1**, **FPB-RA4T1**, plus the emulated **RA8P1** target): a register-level HAL written directly from the Hardware User's Manuals (no Renesas FSP code), first-party RTOS, USB, TCP/IP, BLE, TLS 1.3, storage, graphics, and Ethos-U55 NPU stacks built with **Zig 0.17.0 + LLD** (zero linked C/C++ SOUP), and a host emulator ([ra8-emulator](https://github.com/bsikar/ra8-emulator)) that boots the unmodified ELFs. All three physical boards run both emulation-in-the-loop (EIL) and live hardware-in-the-loop (HIL) via [ra8-ci](https://github.com/bsikar/ra8-ci).

## Shape of the system

<img src="docs/diagrams/system_map.svg" alt="RA8 system map: the RA8D2 package with its Cortex-M85 split into Secure and Non-Secure worlds, loadable modules above a resident base image that owns the media service, a Cortex-M33 with its own image, a mailbox between the cores, one SPI protobuf RPC to the ESP32-C6, and the three apps/ source categories" width="100%">

Three layers make up the pure-Zig repository (0 first-party `.c`/`.h` files): `libs/` (`libs/ra8_soc/` SoC registers and shared boot code, `libs/arch_armv8m/` Armv8-M core primitives, `libs/ra8_posix/` host POSIX adapters, `ra8_*` chip/board drivers, `if*` portable interfaces, and portable `fw_*` subsystems such as `fw_rtos`, `fw_tls`, `fw_fs`, `fw_gfx`, `fw_widget`, `fw_npu`, `fw_translate`, and `fw_audio`) and the emulator form the reusable platform; `examples/` holds per-library demos; and `apps/` holds standalone reference applications structured as independent consumers that never share code back into `libs/`. Alongside them sit `tests/` (host unit tests, never cross-compiled; package unit tests also live inline below the strict column-0 `// --- tests ---` marker), `tools/`, `scripts/`, `coprocessor/` (ESP32-C6 companion firmware), and `docs/`.

## Running it

```sh
just apps::example::list        # list the firmware examples
just apps::build <app>          # cross-compile one, e.g. just apps::build blink
just apps::emulator::run <app>  # boot it on the emulator, no board
just tests::build               # host unit tests
```

Running `just` prints the grouped target reference derived from the justfiles, so unlike a static command list it cannot drift. Building requires **Zig 0.17.0** (`zig build` + LLD handle all cross-compilation and linking). On a fresh clone, install the repository-local Python environment and git hooks with `just setup` (or `scripts/dev/setup_python.sh`); it requires only Git, Python in the range declared by `pyproject.toml`, `just`, and trusted CA certificates. For the full pinned container environment, open the workspace with `.devcontainer/` using Podman, Docker, or nerdctl.

## The emulator

The emulator lives in [ra8-emulator](https://github.com/bsikar/ra8-emulator) and is pinned here as a submodule at `tools/ra8_emulator` (`git submodule update --init`). It boots the unmodified cross-compiled `.elf` -- the same image that flashes to a board -- on an emulated Cortex-M over a modelled RA8 peripheral space, exposing the GLCDC framebuffer alongside live USB, UART, IRQ, touch, and Ethos-U55 NPU state. A browser workbench (`ra8_emulator serve` + `src/interfaces/gui/` in `tools/ra8_emulator`) provides an interactive time-travel debugger; booting, MMIO reporting, console capture, and frame dumps run headless from the CLI.

## Hardware

Four board/target profiles live under `libs/ra8_board_*`, with all three physical boards exercised across both EIL and live HIL in [ra8-ci](https://github.com/bsikar/ra8-ci):

- **EK-RA8D2** (`R7KA8D2KFLCAC`, `libs/ra8_board_ek_ra8d2`): dual-core Cortex-M85 @ 1 GHz + Cortex-M33 @ 250 MHz, 1 MB MRAM, 1.6 MB ECC SRAM, 64 MB Octo-SPI flash, 64 MB SDRAM, 7.0-inch 1024x600 parallel TFT, OV5640 camera, and on-board J-Link OB.
- **FPB-RA8E1** (`R7FA8E1AFDCFB`, `libs/ra8_board_fpb_ra8e1`): Cortex-M85 Fast Prototyping Board with on-board J-Link OB.
- **FPB-RA4T1** (`R7FA4T1BB3CFM`, `libs/ra8_board_fpb_ra4t1`): Cortex-M33 Fast Prototyping Board with on-board J-Link OB.
- **RA8P1** (`libs/ra8_board_ra8p1`): dual-core Cortex-M85 + Cortex-M33 + Ethos-U55-256 NPU target, exercised via `ra8_emulator --part ra8p1`.

Flashing and debugging physical hardware require the SEGGER J-Link tools (or OpenOCD for RAM-resident debug). Local probe settings live in a gitignored `.env` (`.env.example`), and `just apps::hardware` lists the local flash, debug, Ozone, and serial monitor commands under `scripts/dev/`.

## RA8 Ecosystem

| Repository | Description |
| :--- | :--- |
| [`bsikar/ra8-firmware`](https://github.com/bsikar/ra8-firmware) | Pure-Zig bare-metal firmware for Renesas RA MCUs (`EK-RA8D2`, `FPB-RA8E1`, `FPB-RA4T1`, `RA8P1`): register-level HAL, first-party RTOS/USB/TCP-IP/BLE/TLS stacks, EIL & HIL |
| [`bsikar/ra8-emulator`](https://github.com/bsikar/ra8-emulator) | Cortex-M85/M55/M33 emulator & time-travel debugger in Zig (Ethos-U55 NPU, GDB/DAP, Angular PWA workbench) |
| [`bsikar/ra8-ci`](https://github.com/bsikar/ra8-ci) | Self-hosted multi-tier GitHub Actions scale-set plane (Azure, GCP Spot, Proxmox, Hyper-V), shared Zig cache, telemetry dashboard & leased HIL bench |
| [`bsikar/ra8-hardware`](https://github.com/bsikar/ra8-hardware) | Rev 1 RA8P1 e-reader & portable/desktop audiophile DAP hardware design (KiCad schematics, PCB, math checks & `ngspice` sims) |

## CI

Checks in [ra8-ci](https://github.com/bsikar/ra8-ci) ([`.github/workflows/ci.yml`](.github/workflows/ci.yml)) run the same targets available locally via `just`. See [`DEVELOPMENT.md`](DEVELOPMENT.md) for both the native Linux workflow and `.devcontainer/`.

## Docs

[`docs/README.md`](docs/README.md) indexes the in-tree reference shelf under [`docs/`](docs/). Start at [`DEVELOPMENT.md`](DEVELOPMENT.md) for local tooling and CI checks, [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) for system structure, [`docs/STYLE_GUIDE.md`](docs/STYLE_GUIDE.md) and [`docs/RING_AND_WORLD.md`](docs/RING_AND_WORLD.md) for coding/ring rules, [`CONTRIBUTING.md`](CONTRIBUTING.md) for contribution workflow, and [`docs/reference/`](docs/reference/) for the datasheets and Hardware User's Manuals cited across register accesses.

## License

MIT. See [`LICENSE.txt`](LICENSE.txt).
