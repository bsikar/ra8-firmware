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
just apps::emulator::only <app>  # boot it on the emulator (ra8_eil), no board
just tests::build  # host unit tests
```

Run `just` for the grouped target reference. Prerequisites: **Zig 0.17.0** (`zig build` + LLD), **`just`** (task runner), and **`uv`** (managed automatically by `just setup` for the repo-local Python environment and git hooks; see [`AGENTS.md`](AGENTS.md), [`CONTRIBUTING.md`](CONTRIBUTING.md), and [`docs/TOOLCHAIN.md`](docs/TOOLCHAIN.md)). The `ra8-emulator` package is pinned in `tools/eil_harness/build.zig.zon` (for `zig build eil` / `just apps::emulator::eil` / `just apps::emulator::only <app>`) and `tests/eil/build.zig.zon` (for Tier-2 EIL suites); build the standalone emulator CLI via `just apps::emulator::cli-canary` (see [`docs/DEBUG.md`](docs/DEBUG.md) for GDB, DAP, and `--debug`).

## Hardware

Board profiles live under `libs/boards/` -- four Renesas RA targets (`ra8_board_ek_ra8d2`, `ra8_board_fpb_ra8e1`, `ra8_board_fpb_ra4t1`, `ra8_board_ra8p1`) plus a portable multi-architecture smoke profile (`fw_board_rp2350`) -- with detailed specs in [`docs/HARDWARE_BRINGUP.md`](docs/HARDWARE_BRINGUP.md) and [`docs/reference/ra8p1_vs_ra8d2.md`](docs/reference/ra8p1_vs_ra8d2.md). All three physical RA boards are exercised across EIL and live HIL. Flashing and debugging physical hardware use SEGGER J-Link (or OpenOCD for RAM-resident debug); configure probe settings in `.env` (`.env.example`) and run `just apps::hardware` to list hardware recipes.

## RA8 Ecosystem

| Repository | Description |
| :--- | :--- |
| [`bsikar/ra8-firmware`](https://github.com/bsikar/ra8-firmware) | Pure-Zig bare-metal firmware for Renesas RA MCUs (`EK-RA8D2`, `FPB-RA8E1`, `FPB-RA4T1`, `RA8P1`): register-level HAL, first-party RTOS/USB/TCP-IP/BLE/TLS stacks, EIL & HIL |
| [`bsikar/ra8-emulator`](https://github.com/bsikar/ra8-emulator) | Cortex-M85/M55/M33 emulator & time-travel debugger in Zig (Ethos-U55 NPU, GDB/DAP, WebSocket RPC, MCP) |
| [`bsikar/ra8-hardware`](https://github.com/bsikar/ra8-hardware) | Rev 1.1 RA8P1 6" E-Ink e-reader, audiophile DAP & 12 MP camera open-hardware design (23 KiCad sheets, 16-layer PCB, `ngspice` sims, CNC enclosure) |
| [`bsikar/ra8-dap-ereader`](https://github.com/bsikar/ra8-dap-ereader) | Dual-core RA8P1 e-reader & audiophile DAP product firmware, board BSP, first-party `fw_os` apps, and 25-IC `ra8-emulator` virtual twin |
| [`bsikar/ra8-ci`](https://github.com/bsikar/ra8-ci) | Self-hosted multi-tier GitHub Actions scale-set plane (Azure, GCP Spot, Proxmox, Hyper-V), shared Zig cache, telemetry dashboard & leased HIL bench |
| [`bsikar/ra8-vscode`](https://github.com/bsikar/ra8-vscode) | Lean VS Code companion extension for `ra8-emulator` (DAP debugger, live GLCDC/e-paper board panel, target UART) |
| [`bsikar/ra8-target-model`](https://github.com/bsikar/ra8-target-model) | Pure-Zig zero-dependency Renesas RA (RA8/RA4) target memory map, bus, device & seam symbol model |
| [`bsikar/fw-rpc`](https://github.com/bsikar/fw-rpc) | Freestanding zero-heap Zig RPC core shared by `ra8-firmware`, `ra8-emulator`, and `ra8-dap-ereader` |
| [`bsikar/zig-mcp`](https://github.com/bsikar/zig-mcp) | Zero-dependency pure-Zig Model Context Protocol (MCP 2025-11-25) server SDK (stdio & Streamable HTTP/SSE) |
| [`bsikar/fw-pdf`](https://github.com/bsikar/fw-pdf) | Standalone freestanding zero-heap Zig PDF 1.7/2.0 & DjVu rendering engine |
| [`bsikar/fw-translate`](https://github.com/bsikar/fw-translate) | Standalone freestanding zero-heap Zig offline manga/comic translation runtime (Cortex-M85 / Ethos-U55) & model/eval tools |

## License

MIT. See [`LICENSE.txt`](LICENSE.txt).
