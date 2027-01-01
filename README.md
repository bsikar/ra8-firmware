# ra8-firmware

[![ra8-ci](https://img.shields.io/github/actions/workflow/status/bsikar/ra8-firmware/ci.yml?branch=dev&label=ra8-ci)](https://github.com/bsikar/ra8-firmware/actions/workflows/ci.yml)
[![Tests: host suites](https://img.shields.io/badge/Tests-host%20suites-blue)](https://github.com/bsikar/ra8-firmware/actions/workflows/ci.yml)
[![EIL: ra8-emulator](https://img.shields.io/badge/EIL-ra8--emulator-blueviolet)](https://github.com/bsikar/ra8-emulator)
[![HIL: 3 live boards](https://img.shields.io/badge/HIL-3%20live%20boards-success)](https://github.com/bsikar/ra8-firmware/actions/workflows/ci.yml)
![EK-RA8D2 (CM85+CM33)](https://img.shields.io/badge/EK--RA8D2-CM85%2BCM33-informational)
![FPB-RA8E1 (CM85)](https://img.shields.io/badge/FPB--RA8E1-CM85-informational)
![FPB-RA4T1 (CM33)](https://img.shields.io/badge/FPB--RA4T1-CM33-informational)
![RA8P1 (emulated)](https://img.shields.io/badge/RA8P1-emulated-lightgrey)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE.txt)

Bare-metal Zig firmware for Renesas RA microcontrollers: a register-level HAL written directly from the Hardware User's Manuals (no Renesas FSP code), RTOS, USB, TCP/IP, BLE, TLS 1.3, storage, graphics, and Ethos-U55 NPU stacks built with **Zig 0.17.0 + LLD**, and unmodified-ELF emulation via [`bsikar/ra8-emulator`](https://github.com/bsikar/ra8-emulator).

## Architecture

<img src="docs/diagrams/system_map.svg" alt="RA8 system map: the RA8D2 package with its Cortex-M85 split into Secure and Non-Secure worlds, loadable fw_rtos .fwapp modules above a resident base image, a Cortex-M33 with its own image, a mailbox between the cores, one SPI protobuf RPC to the ESP32-C6, and the domain-grouped libs/, flattened examples/, and tools/ source layout" width="100%">

Organized around domain-grouped libraries in [`libs/`](libs/README.md) (`core/`, `os/`, `drivers/`, `boards/`, `hal/`, `codecs/`, `net/`, `security/`), board apps and RTOS modules in [`examples/`](examples/README.md), host tools in [`tools/`](tools/README.md), host tests in `tests/`, ESP32-C6 companion firmware in `coprocessor/`, and guides in [`docs/`](docs/README.md). Product firmware for the e-reader/DAP lives in [`bsikar/ra8-dap-ereader`](https://github.com/bsikar/ra8-dap-ereader).

## Quick Start

Requires **Zig 0.17.0** (`zig build` + LLD), **`just`**, and **`uv`** (see [`docs/TOOLCHAIN.md`](docs/TOOLCHAIN.md) and [`CONTRIBUTING.md`](CONTRIBUTING.md)):

```sh
just setup                      # create repo-local .venv and configure git hooks
just apps::example::list        # list firmware examples
just apps::build <app>          # cross-compile one, e.g. just apps::build blink
just apps::emulator::only <app> # boot it on ra8-emulator (no board required)
just tests::build               # host unit tests
zig build                       # build default Zig library archives to zig-out/lib/
```

Run `just` for the grouped target reference. Active development and PRs target `dev`; `main` tracks tagged releases (see [`CONTRIBUTING.md`](CONTRIBUTING.md)). The emulator is pinned in `tools/eil_harness/build.zig.zon` and `tests/eil/build.zig.zon` (build the standalone CLI via `just apps::emulator::cli-canary`; see [`docs/DEBUG.md`](docs/DEBUG.md) for GDB, DAP, and `--debug`).

## Consuming as a Zig Dependency

Downstream Zig packages (such as `bsikar/ra8-dap-ereader`) can pin `ra8-firmware` in `build.zig.zon` and import any of its 8 exported modules via `b.dependency("ra8_firmware", .{}).module("<name>")`:

| Exported module | Source | Notes |
|-----------------|--------|-------|
| `fw_rpc` | re-exported from `bsikar/fw-rpc` | Target-agnostic RPC framing/session library |
| `ra8_target_model` | re-exported from `bsikar/ra8-target-model` | RA8 memory-map, bus, IRQ, and board model |
| `ra8_regs` | `libs/hal/ra8_hal` | Hand-written RA8 MMIO register definitions |
| `fw_deflate` | `libs/codecs/fw_deflate` | Freestanding RFC 1951/1950/1952 DEFLATE/zlib/gzip and ZIP |
| `fw_gfx` | `libs/os/fw_gfx` | Portable 2D graphics and host surface renderer |
| `fw_widget` | `libs/os/fw_widget` | Portable widget library (callback-painted) |
| `panel_paint` | `libs/os/fw_widget` | Panel paint adapter over `fw_gfx` |
| `fw_widget_host` | `libs/os/fw_widget` | Host CPU canvas and widget desktop renderer |

> **Diamond-dependency note:** `fw_rpc` and `ra8_target_model` are re-exported from standalone repositories (`bsikar/fw-rpc`, `bsikar/ra8-target-model`). If your package also imports either repository directly, import it from one source (or pin matching versions) so Zig comptime types stay identical across module boundaries.

```zig
const ra8_fw = b.dependency("ra8_firmware", .{});
my_mod.addImport("fw_deflate", ra8_fw.module("fw_deflate"));
my_mod.addImport("fw_widget", ra8_fw.module("fw_widget"));
```

## Hardware

Board profiles live under `libs/boards/` -- four Renesas RA targets (`ra8_board_ek_ra8d2`, `ra8_board_fpb_ra8e1`, `ra8_board_fpb_ra4t1`, `ra8_board_ra8p1`) plus a portable smoke profile (`fw_board_rp2350`) -- with detailed specs in [`docs/HARDWARE_BRINGUP.md`](docs/HARDWARE_BRINGUP.md) and [`docs/reference/ra8p1_vs_ra8d2.md`](docs/reference/ra8p1_vs_ra8d2.md). All three physical RA boards run across EIL and live HIL using [`bsikar/ra8-probe`](https://github.com/bsikar/ra8-probe) (`ra8_probe`) over on-board J-Link OB USB or CMSIS-DAP probes (with OpenOCD and SEGGER Ozone available as optional alternatives); configure probe settings in `.env` (`.env.example`) and run `just apps::hardware` for flashing and debug recipes.

Part of the [RA8 ecosystem](https://github.com/search?q=user%3Absikar+topic%3Ara8&type=repositories).

## License

MIT. See [`LICENSE.txt`](LICENSE.txt).
