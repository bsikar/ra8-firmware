# tests/

Host-side tests, compiled with the host toolchain and never cross-compiled --
the target build is the root `build.zig`. `just tests::local::run all` runs them.

`tests/build.zig` and `tests/zig_host/*.zig` register pure-Zig host tests
under each category's `tests/` or `src/` directory and app-local suites
under `apps/shared_libs/*/tests/` or `apps/board/stand_alone/*/tests/`.
Example-local tests and suites needing special host fakes are defined in
`tests/zig_host/*.zig`. The runner enforces a shrink-only test count floor
so a moved directory cannot silently reduce the suite.

The `tests/` root contains `build.zig` and `build.zig.zon`. Compiled host
test categories keep Zig test files under `<category>/tests/` (and shared
helpers/mocks under `<category>/src/` or `support/zig/`).

The deliberate exemptions are non-code assets and build machinery. Fixture
payloads stay below `fixtures/`, fuzz corpora stay below `fuzz/corpus/`, pinned
and pinned renders stay below `golden/`. Those
files are inputs or configuration rather than compiled source/header units.

## Subdirectories

The `tests-readme` check reads the first
cell of each row below and fails if it drifts from the tree in either direction
-- an undescribed subdirectory, or a row whose subdirectory is gone.

| Subdirectory | What it holds |
|---|---|
| `bench/` | Host microbenchmarks under `src/` (`bench_ra8_*.zig`), not correctness tests, each printing a CSV `name,iterations,ns_per_op,MB_per_s` row. |
| `core/` | Core library unit tests: `fw_core`, memory arenas, ring buffers, math, timestamping, error reporting, and task scheduler tests. |
| `fixtures/` | Committed input data, grouped by kind: `webp/` decode bitstreams (also the fuzz seed corpus), `epub/` a real-EPUB probe harness, `fw_fs/` a gzipped exFAT image, and the unzipped EPUB source trees the rabook parity tests read. |
| `fuzz/` | Fuzz harnesses under `src/` (`fuzz_*.zig`) and seed corpora under `corpus/`; `scripts/checks/run_fuzz.sh` drives local runs. |
| `golden/` | Pinned reference renders. Currently gzipped PPM framebuffers of the `ereader_ui` example, produced deterministically by `ra8_emulator` and compared by `scripts/gen/ereader_golden.py` (invoked via `scripts/emu/smoke.sh ereader_ui`). |
| `graphics/` | Graphics subsystem and display pipeline unit tests: GLCDC display controller, DRW2D vector accelerator, E-Ink refresh, and pixel format transforms. |
| `if/` | Host vectors for the `libs/if` intent ports (clock, PWM, timer): each port is tested through a fake binding and against its RA8 adapter (`*_ra8_test.zig`). |
| `hal/` | Hardware Abstraction Layer peripheral tests: GPIO, Timer, RTC, WDT, SPI, I2C, SCI, DMAC, DTC, CAC, and POEG. |
| `host/` | Portable host tests linking a narrow source subset -- `host/tests/exfat_fs_test.zig` exercises `fw_fs` across macOS and Linux. Registered in `tests/zig_host/storage_tests.zig`. |
| `misc/` | Miscellaneous subsystem and helper unit tests. |
| `mocks/` | Pure-Zig hardware fakes linked in place of real peripherals for host tests: a programmable MMIO fault seam, fake mmap'd register RAM, and fake DMA, IRQ, time, world, XSPI flash, and NOR wear-level backends. |
| `net/` | Network stack and protocol tests: Ethernet MAC, `ra8_tcpip` / `ra8_net_pal` integrations, socket layers, and transport protocols. |
| `security/` | Cryptography and security tests: RSIP engine, TRNG entropy, TrustZone NSC veneers, and memory protection. |
| `storage/` | File system and storage driver tests: `fw_fs` FAT12/16/32/exFAT, SDHI controller, `fw_ftl` / `ra8_wear_level` NOR, and XSPI flash memory. |
| `support/` | Shared Zig test utilities and contract helpers under `zig/`. These are imported explicitly where needed and are not discovered as standalone tests. |
| `usb/` | USB controller and class tests: USBFS/USBHS controllers, device mode, host stack, CDC-ACM, MSC, and HID classes. |
| `wireless/` | Wireless and coprocessor interface tests: ESP32-C6 link protocol, Wi-Fi command framing, and BLE transport. |
| `zig_build_graph/` | Unit tests for the root build graph (`build.zig` + `zig_build/`): app manifests, app shapes, build types, command surface, CPU1 images, cross-build rules, ELF tool, middleware parity, and linker scripts. |
| `zig_host/` | Modular Zig build-graph helpers imported by `tests/build.zig` to wire `ra8_hal`, portable `fw_*` packages, and consolidated or standalone host unit-test suites natively in Zig. |
