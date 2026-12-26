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

Pure-Zig bare-metal firmware for Renesas RA microcontrollers: a register-level HAL written directly from the Hardware User's Manuals (no Renesas FSP code), first-party RTOS, USB, TCP/IP, BLE, TLS 1.3, storage, graphics, and Ethos-U55 NPU stacks built with **Zig 0.17.0 + LLD**, and unmodified-ELF emulation via [bsikar/ra8-emulator](https://github.com/bsikar/ra8-emulator).

## Shape of the system

<img src="docs/diagrams/system_map.svg" alt="RA8 system map: the RA8D2 package with its Cortex-M85 split into Secure and Non-Secure worlds, loadable fw_rtos .fwapp modules above a resident base image, a Cortex-M33 with its own image, a mailbox between the cores, one SPI protobuf RPC to the ESP32-C6, and the domain-grouped libs/, flattened examples/, and tools/ source layout" width="100%">

The pure-Zig repository is organized around domain-grouped reusable libraries under [`libs/`](libs/README.md) (`core/`, `os/`, `drivers/`, `boards/`, `hal/`, `codecs/`, `net/`, `security/`), flattened board applications and RTOS modules under [`examples/`](examples/README.md) (`ek_ra8d2/`, `fpb_ra8e1/`, `fpb_ra4t1/`, `ra8p1_foundation/`, `rtos_modules/`), host utilities under [`tools/`](tools/README.md), `tests/` (host unit and fuzz suites, never cross-compiled), `build/`, `scripts/`, `coprocessor/` (ESP32-C6 companion firmware), and [`docs/`](docs/README.md). E-reader/book/EPUB packages live in [`bsikar/ra8-dap-ereader`](https://github.com/bsikar/ra8-dap-ereader).

## Running it

```sh
just apps::example::list  # list the firmware examples
just apps::build <app>  # cross-compile one, e.g. just apps::build blink
just apps::emulator::run <app>  # boot it on the emulator, no board
just tests::build  # host unit tests
```

Run `just` for the grouped target reference. Building requires **Zig 0.17.0** (`zig build` + LLD); on a fresh clone run `just setup` for the repo-local Python environment and git hooks (see [`AGENTS.md`](AGENTS.md), [`CONTRIBUTING.md`](CONTRIBUTING.md), and [`docs/TOOLCHAIN.md`](docs/TOOLCHAIN.md)). The emulator commit is pinned in `ci/ci-config.json` and auto-resolved by `scripts/emu/resolve_emulator.sh` (override with `RA8_EMULATOR` or `RA8_EMULATOR_DIR`; see [`docs/DEBUG.md`](docs/DEBUG.md) for GDB, DAP, `--debug`, and `serve`).

## Hardware

Board profiles for the four targets live under `libs/boards/ra8_board_*` (detailed specs in [`docs/HARDWARE_BRINGUP.md`](docs/HARDWARE_BRINGUP.md) and [`docs/reference/ra8p1_vs_ra8d2.md`](docs/reference/ra8p1_vs_ra8d2.md)), with all three physical boards exercised across EIL and live HIL. Flashing and debugging physical hardware use SEGGER J-Link (or OpenOCD for RAM-resident debug); configure probe settings in `.env` (`.env.example`) and run `just apps::hardware` to list hardware recipes.

## RA8 Ecosystem

| Repository | Description |
| :--- | :--- |
| [`bsikar/ra8-firmware`](https://github.com/bsikar/ra8-firmware) | Pure-Zig bare-metal firmware for Renesas RA MCUs: register-level HAL, first-party RTOS/USB/TCP-IP/BLE/TLS stacks, EIL & HIL |
| [`bsikar/ra8-emulator`](https://github.com/bsikar/ra8-emulator) | Cortex-M85/M55/M33 emulator & time-travel debugger in Zig (Ethos-U55 NPU, GDB/DAP, WebSocket RPC) |
| [`bsikar/ra8-ci`](https://github.com/bsikar/ra8-ci) | Self-hosted multi-tier GitHub Actions scale-set plane (Azure, GCP Spot, Proxmox, Hyper-V), shared Zig cache, telemetry dashboard & leased HIL bench |
| [`bsikar/ra8-hardware`](https://github.com/bsikar/ra8-hardware) | Rev 1 RA8P1 e-reader & portable/desktop audiophile DAP hardware design (KiCad schematics, PCB, math checks & `ngspice` sims) |
| [`bsikar/ra8-dap-ereader`](https://github.com/bsikar/ra8-dap-ereader) | Dual-core RA8D2/RA8P1 e-reader firmware consuming reusable `fw_*` & `ra8_*` libraries |
| [`bsikar/fw-rpc`](https://github.com/bsikar/fw-rpc) | Zero-dependency framed binary RPC library for freestanding Zig and host tools |
| [`bsikar/ra8-target-model`](https://github.com/bsikar/ra8-target-model) | Zero-dependency Renesas RA8/RA4 MCU memory maps, bus specs, and target descriptors |
| [`bsikar/zig-mcp`](https://github.com/bsikar/zig-mcp) | Zero-dependency Model Context Protocol (MCP) server library in pure Zig |

## License

MIT. See [`LICENSE.txt`](LICENSE.txt).
