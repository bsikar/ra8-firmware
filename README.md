# ra8-firmware

[![ra8-ci](https://img.shields.io/github/actions/workflow/status/bsikar/ra8-firmware/ci.yml?branch=main&label=ra8-ci)](https://github.com/bsikar/ra8-firmware/actions/workflows/ci.yml)
[![Tests: host suites](https://img.shields.io/badge/Tests-host%20suites-blue)](https://github.com/bsikar/ra8-firmware/actions/workflows/ci.yml)
[![EIL: ra8-emulator](https://img.shields.io/badge/EIL-ra8--emulator-blueviolet)](https://github.com/bsikar/ra8-emulator)
[![HIL: 3 live boards](https://img.shields.io/badge/HIL-3%20live%20boards-success)](https://github.com/bsikar/ra8-firmware/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE.txt)

Pure-Zig bare-metal firmware for Renesas RA microcontrollers: a register-level HAL written directly from the Hardware User's Manuals (no Renesas FSP code), first-party RTOS, USB, TCP/IP, BLE, TLS 1.3, storage, graphics, and Ethos-U55 NPU stacks built with **Zig 0.17.0 + LLD**, and unmodified-ELF emulation via [ra8-emulator](https://github.com/bsikar/ra8-emulator).

## Shape of the system

<img src="docs/diagrams/system_map.svg" alt="RA8 system map: the RA8D2 package with its Cortex-M85 split into Secure and Non-Secure worlds, loadable fw_rtos .ra8app modules above a resident base image, a Cortex-M33 with its own image, a mailbox between the cores, one SPI protobuf RPC to the ESP32-C6, and the three apps/ source categories" width="100%">

Three layers make up the pure-Zig repository: [`libs/`](libs/README.md) (`ra8_hal`, `fw_arch_armv8m`, `ra8_posix`, `ra8_*` chip/board drivers, `if*` portable seams, and portable `fw_*` subsystems) and the emulator form the reusable platform; [`examples/`](examples/README.md) holds per-library demos; and `apps/` holds standalone reference applications that never share code back into `libs/`. Alongside them sit `tests/` (host unit tests, never cross-compiled), [`tools/`](tools/README.md), `scripts/`, `coprocessor/` (ESP32-C6 companion firmware), and [`docs/`](docs/README.md).

## Running it

```sh
just apps::example::list        # list the firmware examples
just apps::build <app>          # cross-compile one, e.g. just apps::build blink
just apps::emulator::run <app>  # boot it on the emulator, no board
just tests::build               # host unit tests
```

Run `just` for the grouped target reference. Building requires **Zig 0.17.0** (`zig build` + LLD); on a fresh clone run `just setup` (or open `.devcontainer/`) for the repo-local Python environment and git hooks (see [`docs/TOOLCHAIN.md`](docs/TOOLCHAIN.md)). The emulator commit is pinned in `ci/ci-config.json` and auto-resolved by `scripts/emu/resolve_emulator.sh` (override with `RA8_EMULATOR` or `RA8_EMULATOR_DIR`; see [`docs/DEBUG.md`](docs/DEBUG.md) for GDB, DAP, `--debug`, and `serve`).

## Hardware

| Board | Part & Profile | Cores & Key Specs | Validation |
| :--- | :--- | :--- | :--- |
| **EK-RA8D2** | `R7KA8D2KFLCAC` (`libs/ra8_board_ek_ra8d2`) | CM85 @ 1 GHz + CM33 @ 250 MHz, 1 MB MRAM, 1.6 MB ECC SRAM, 64 MB OSPI, 64 MB SDRAM, 7.0" 1024x600 TFT, OV5640, J-Link OB | EIL + live HIL |
| **FPB-RA8E1** | `R7FA8E1AFDCFB` (`libs/ra8_board_fpb_ra8e1`) | Cortex-M85 Fast Prototyping Board, J-Link OB | EIL + live HIL |
| **FPB-RA4T1** | `R7FA4T1BB3CFM` (`libs/ra8_board_fpb_ra4t1`) | Cortex-M33 Fast Prototyping Board, J-Link OB | EIL + live HIL |
| **RA8P1** | `R7KA8P1KFLCAC` (`libs/ra8_board_ra8p1`) | CM85 + CM33 + Ethos-U55-256 NPU | EIL (`--part ra8p1`) |

Flashing and debugging physical hardware use SEGGER J-Link (or OpenOCD for RAM-resident debug); configure probe settings in `.env` (`.env.example`) and run `just apps::hardware` to list hardware recipes.

## RA8 Ecosystem

| Repository | Description |
| :--- | :--- |
| [`bsikar/ra8-firmware`](https://github.com/bsikar/ra8-firmware) | Pure-Zig bare-metal firmware for Renesas RA MCUs: register-level HAL, first-party RTOS/USB/TCP-IP/BLE/TLS stacks, EIL & HIL |
| [`bsikar/ra8-emulator`](https://github.com/bsikar/ra8-emulator) | Cortex-M85/M55/M33 emulator & time-travel debugger in Zig (Ethos-U55 NPU, GDB/DAP, WebSocket RPC) |
| [`bsikar/ra8-ci`](https://github.com/bsikar/ra8-ci) | Self-hosted multi-tier GitHub Actions scale-set plane (Azure, GCP Spot, Proxmox, Hyper-V), shared Zig cache, telemetry dashboard & leased HIL bench |
| [`bsikar/ra8-hardware`](https://github.com/bsikar/ra8-hardware) | Rev 1 RA8P1 e-reader & portable/desktop audiophile DAP hardware design (KiCad schematics, PCB, math checks & `ngspice` sims) |

## Docs

Start at [`docs/README.md`](docs/README.md) for the full documentation index, [`AGENTS.md`](AGENTS.md) for repository working rules, and [`CONTRIBUTING.md`](CONTRIBUTING.md) for setup, CI ([`.github/workflows/ci.yml`](.github/workflows/ci.yml)), and contribution workflow.

## License

MIT. See [`LICENSE.txt`](LICENSE.txt).
