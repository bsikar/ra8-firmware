# ra8-firmware

[![ra8-ci](https://img.shields.io/github/actions/workflow/status/bsikar/ra8-firmware/ci.yml?branch=dev&label=ra8-ci)](https://github.com/bsikar/ra8-firmware/actions/workflows/ci.yml)
[![Tests: host suites](https://img.shields.io/badge/Tests-host%20suites-blue)](https://github.com/bsikar/ra8-firmware/actions/workflows/ci.yml)
[![EIL: ra8-emulator](https://img.shields.io/badge/EIL-ra8--emulator-blueviolet)](https://github.com/bsikar/ra8-emulator)
[![HIL: 3 live boards](https://img.shields.io/badge/HIL-3%20live%20boards-success)](https://github.com/bsikar/ra8-firmware/actions/workflows/ci.yml)
![EK-RA8D2 (CM85+CM33)](https://img.shields.io/badge/EK--RA8D2-CM85%2BCM33-informational)
![FPB-RA8E1 (CM85)](https://img.shields.io/badge/FPB--RA8E1-CM85-informational)
![FPB-RA4T1 (CM33)](https://img.shields.io/badge/FPB--RA4T1-CM33-informational)
![RA8P1 (emulated)](https://img.shields.io/badge/RA8P1-emulated-lightgrey)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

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

Downstream Zig packages (such as `bsikar/ra8-dap-ereader`) can pin `ra8-firmware` in `build.zig.zon` and import any of its 60 exported modules (see `exported_modules` in `build.zig`) via `b.dependency("ra8_firmware", .{}).module("<name>")`:

| Domain | Exported modules | Source |
|--------|------------------|--------|
| **Core, HAL, Target Model & RPC** | `ra8_hal`, `ra8_hal_options`, `ra8_regs`, `ra8_target_model`, `ra8_mpu`, `fw_rpc`, `fw_core`, `fw_arch_armv8m`, `fw_wdt_supervisor`, `fw_rtos` | `libs/hal/`, `libs/core/`, `libs/os/`, plus re-exports of `bsikar/ra8-target-model` (`v0.1.5`) and `bsikar/fw-rpc` (`v0.1.3`) |
| **Boards** | `ra8_board_ek_ra8d2`, `ra8_board_ra8p1`, `ra8_board_fpb_ra8e1`, `ra8_board_fpb_ra4t1` | `libs/boards/` |
| **Networking & Wireless** | `fw_c6link`, `ra8_c6proto`, `ra8_ble_host`, `ra8_tcpip`, `fw_wifi` | `libs/net/` |
| **Security, OTA & DFU** | `fw_tls`, `fw_crypto`, `fw_ota`, `fw_update`, `ra8_dfu`, `ra8_rot` | `libs/security/`, `libs/os/` |
| **I/O, Display, USB, Storage & Audio** | `ra8_display_pal`, `ra8_ext_ic`, `ra8_io`, `ra8_usb_core`, `ra8_wear_level`, `fw_fs`, `fw_audio` | `libs/drivers/`, `libs/core/` |
| **UI, Graphics, Fonts & Apps** | `fw_app`, `fw_ttf`, `fw_gfx`, `fw_ui`, `fw_widget`, `panel_paint`, `fw_widget_host`, `fw_fonts` | `libs/os/`, `libs/codecs/` |
| **Codecs & NPU** | `fw_deflate`, `fw_jpeg`, `fw_webp`, `fw_imgdec`, `fw_npu` | `libs/codecs/`, `libs/core/` |
| **OS Services & Diagnostics** | `fw_os`, `fw_os_audio`, `fw_os_diagnostics`, `fw_os_security`, `fw_os_sync`, `fw_diag`, `fw_log` | `libs/os/`, `libs/core/` |
| **External IC Drivers** | `fw_drv_audio`, `fw_drv_camera`, `fw_drv_comms`, `fw_drv_display`, `fw_drv_ext`, `fw_drv_power`, `fw_drv_rtc`, `fw_drv_sensors` | `libs/drivers/` |

> **Diamond-dependency note:** `fw_rpc` (`v0.1.3`) and `ra8_target_model` (`v0.1.5`) are re-exported from standalone repositories (`bsikar/fw-rpc`, `bsikar/ra8-target-model`). If your package also imports either repository directly, import it from one source (or pin matching versions) so Zig comptime types stay identical across module boundaries.

```zig
const ra8_fw = b.dependency("ra8_firmware", .{});
my_mod.addImport("fw_deflate", ra8_fw.module("fw_deflate"));
my_mod.addImport("fw_widget", ra8_fw.module("fw_widget"));
```

## Hardware

Board profiles live under `libs/boards/` -- four Renesas RA targets (`ra8_board_ek_ra8d2`, `ra8_board_fpb_ra8e1`, `ra8_board_fpb_ra4t1`, `ra8_board_ra8p1`) plus a portable smoke profile (`fw_board_rp2350`) -- with detailed specs in [`docs/HARDWARE_BRINGUP.md`](docs/HARDWARE_BRINGUP.md) and [`docs/reference/ra8p1_vs_ra8d2.md`](docs/reference/ra8p1_vs_ra8d2.md). All three physical RA boards run across EIL and live HIL using [`bsikar/ra8-probe`](https://github.com/bsikar/ra8-probe) (`ra8_probe` `v0.1.5`) over on-board J-Link OB USB or CMSIS-DAP probes (with OpenOCD and SEGGER Ozone available as optional alternatives); configure probe settings in `.env` (`.env.example`) and run `just apps::hardware` for flashing and debug recipes.

Part of the [RA8 ecosystem](https://github.com/search?q=user%3Absikar+topic%3Ara8&type=repositories).

## License

MIT. See [`LICENSE`](LICENSE).
