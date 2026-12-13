# tests/zig_host/

Standalone Zig 0.17.0 build-graph implementation for the host C and C++ unit
test suites, invoked from `tests/build.zig` without CMake.

## Usage

Run all commands from the `tests/` directory:

```sh
# Build libra8_core_hal.a, ra8_fake_mmap.o, and all migrated Zig archives only
zig build check-core-hal -j2

# Run a single domain suite
zig build test -Dsuite=core -j2
zig build test -Dsuite=security -j2
zig build test -Dsuite=hal -j2

# Filter to matching test names within a suite (or across all suites)
zig build test -Dsuite=security -Dfilter=psa -j2
zig build test -Dsuite=all -Dfilter=ra8_vmem -j2

# Build standalone executables instead of per-module consolidated runners
zig build test -Dsuite=if -Dconsolidate=false -j2

# Compile without executing
zig build build-only -Dsuite=all -j2

# Print discovered test inventory for a selector
zig build list -Dsuite=all -j2

# Run the entire host C/C++ unit test suite (740 tests)
zig build test -Dsuite=all -j2
```

## Architecture

| File | Role |
|---|---|
| `fs_glob.zig` | Deterministic `.c` and directory discovery helpers relative to `tests/` and package dependencies. |
| `paths.zig` | First-party C23 warning profile, measured SOUP warning suppressions, include roots, and Linux host image-base pinning (`0x70000000`). |
| `zig_libs.zig` | Instantiates all migrated first-party Zig static archives (including multi-artifact packages, prefixed freestanding/RA8P1 variants, test-helper `ra8_modem_at`, and the `ra8_c6link` protobuf-c codec soup). |
| `core_hal.zig` | Builds `libra8_core_hal.a` once and `ra8_fake_mmap.o` as a separate object so its `[[gnu::constructor]]` is unconditionally linked into every host test binary. |
| `test_catalog.zig` | Auto-discovers standard tests under `tests/<domain>/src/`, `apps/board/stand_alone/*/tests/src/`, `apps/shared_libs/*/tests/src/`, and `examples/ek_ra8d2/common/network_provision/tests/src/`, plus per-test overrides and standalone flags. |
| `runner.zig` | Generates consolidated per-module runner binaries (forking per test case for isolation) and builds standalone targets, including `zig cc -Wl,--wrap=...` linking for symbol-wrapping coverage tests. |
| `security_tests.zig` | Native Zig unit suites ported from `tests/security/src/*.c` using `translate-c`, `CoreHalBundle`, and `tf_psa_crypto`. |
| `special_tests.zig` | Special C targets outside the auto-glob: freestanding core primitives, standalone exFAT fixture test, real TF-PSA-Crypto suites, RA8P1-gated NPU suites, LevelX storage suites, and `test_alphabet_soup`. |
| `special_wireless_cxx.zig` | Special wireless targets (`ra8_c6link`, NimBLE BLE host, `ra8_wifi` C6 backend, `wifi_hal_join`) and C++17 targets (EPUB/RABOOK XML shims, TFLite-micro op-subset and interpreter suites). |

## Verified Suite Parity (740 Host Tests)

| Suite Selector | Tests | Notes |
|---|---:|---|
| `bench` | 1 | `test_ra8_bench_output` |
| `core` | 22 | Includes standalone `test_ra8_freestanding`, `test_ra8_rand_stub`, `test_ra8_io_stream_posix` |
| `if` | 6 | `fw_if` clock/timer/PWM ports and RA8 adapters |
| `security` | 31 | 30 native Zig suites in `tests/security/tests/*_test.zig` (incl. `test_mbedtls_psa_rng`) plus `test_psa_real_kat` |
| `host` | 2 | `test_ra8_fs_exfat` (decompressed `.gz` fixture) and `test_alphabet_soup` |
| `hal` | 99 | Peripheral HAL unit and MC/DC suites |
| `graphics` | 45 | GLCDC, DRW2D, e-paper, camera, display PAL, OV5640 |
| `net` | 19 | Ethernet, net PAL, URL guard, and `test_ra8_net_provision` |
| `usb` | 39 | USBFS/USBHS, descriptors, classes, and standalone `test_ra8_usb_role_flip` |
| `wireless` | 13 | Standard wireless tests plus all 5 `c6link` (with NimBLE) and 2 `wifi` suites |
| `storage` | 99 | Consolidated `storage`/`storage_io`/`storage_fs`, 5 LevelX/VFS suites, and exFAT |
| `mocks` | 96 | Host fakes, app host twins, and `test_app_wifi_hal_join` |
| `misc` | 159 | General subsystem suites, POSIX FS/host tests, RA8P1 `--wrap`, NPU, TFLM C++, crypto KAT |
| `apps` | 118 | `board_ereader` (11), `app_*` shared libraries (103), `xml_cpp` (3), `test_alphabet_soup` (1) |
| **`all`** | **740** | Deduplicated total across all domain, app, and special suites |

## Intentional Scope Boundaries

The following CMake targets are intentionally outside `tests/build.zig`:

- `test_coverage_compile_all`: coverage-only aggregator built only when `RA8_MCDC=ON`.
- `test_reflow_v2`: opt-in LiteHTML v2 C++ engine test (`REFLOW_USE_LITEHTML=ON`; default builds v1 reflow).
- `test_ra8_shard_tests`: Python test script (`tests/test_shard_tests.py`).
- `test_alphabet_soup_cli_*`: shell/CLI exit-code wrapper checks over the `alphabet_soup` executable.
- Cross-language ABI fixtures (`tests/zig_abi_fixture`, `tests/rust_abi_fixture`, `tests/abi_chain_fixture`): owned by the root `zig build abi` step and CMake ABI contract fragments.
- Per-library native Zig unit tests (`*_zig_tests`): owned by each library's `build.zig` and the root `zig build test-zig` step.
