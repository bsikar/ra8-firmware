# tests/zig_host/

Zig 0.17.0 build-graph implementation for the host unit, fuzz, and benchmark
suites. `graph.zig` is wired into the **root** build
(`tests/zig_build_graph/host_tests.zig` -> `zig build host-tests`), so every
in-tree package comes from the root `Workspace` registry
(`tests/zig_build_graph/workspace`): there is no nested package, no
`tests/build.zig.zon` path dependency, and no second `zig build` process.

## Usage

Run from the repository root:

```sh
# Build ra8_fake_mmap.o and all migrated Zig archives only
zig build host-check-core-hal -j2

# Run a single domain suite
zig build host-tests -Dsuite=core -j2
zig build host-tests -Dsuite=security -j2
zig build host-tests -Dsuite=hal -j2

# Filter to matching test names within a suite (or across all suites)
zig build host-tests -Dsuite=security -Dfilter=psa -j2
zig build host-tests -Dsuite=all -Dfilter=fw_vmem -j2

# Deterministic shard k of n (CI runs 1/4 .. 4/4) and affected-test selection
zig build host-tests -Dshard=1/4
zig build host-tests -Dchanged=libs/fw_box/src/box.zig
zig build host-select-affected -Dchanged=libs/fw_box/src/box.zig

# Compile without executing
zig build host-build-only -Dsuite=all -j2

# Print discovered test inventory for a selector
zig build host-list -Dsuite=all

# Fuzz corpus replay, native fuzzing, and microbenchmarks
zig build host-tests -Dsuite=fuzz
zig build host-tests -Dsuite=fuzz -Dfilter=fuzz_fw_tls --fuzz=10K -j1
zig build host-bench

# Zig unit tests of the sharding and affected-target helpers
zig build host-unit-tests

# Windows loader seam: cross-compile ra8_fake_mmap.o for x86_64-windows-gnu
zig build host-fake-mmap-windows
```

`-Dzig-optimize=<mode>` (default `safe`) selects the optimization mode of every
in-tree package instantiated through the workspace; `-Dhost-optimize=<mode>`
(default `debug`) selects it for the test executables and their glue modules.

`tests/build.zig` forwards `cd tests && zig build <step>` (`test`, `build-only`,
`fuzz`, `bench`, `unit-tests`, `select-affected`, `list`, `mocks-support`,
`check-core-hal`, `epub-probe`) and the `-D` options above to the `host-*`
steps of the root build, so existing invocations keep working. `--fuzz` and `-j`
apply to the root invocation only.

## Architecture

| File | Role |
|---|---|
| `graph.zig` | Declares the `-Dsuite` / `-Dfilter` / `-Dzig-optimize` / `-Dhost-optimize` options and the `host-*` steps, plans `-Dshard` / `-Dchanged` selection, and wires every suite file below. |
| `repo.zig` | Maps the `tests/`-relative source paths in the suite tables (`../` reaches the repository root) onto the root build, and resolves the repository root. |
| `zig_libs.zig` | Instantiates all migrated first-party Zig static archives through the workspace (multi-artifact packages, prefixed freestanding/RA8P1 variants, test-helper `fw_modem_at`, `ra8_posix` with and without `posix_test`). |
| `core_hal.zig` | Builds `ra8_fake_mmap.o` as a separate object so its constructor is unconditionally linked into every host test binary, and pins the Linux host image base (`0x70000000`). |
| `mocks_support.zig` | Zig host mock and support libraries (`ra8_test_mocks`, `ra8_c6_model`, `ra8_support_*`, `lx_nor_fake_ram`, `ra8_fake_mmap`). |
| `*_tests.zig` | Per-domain suite tables and wiring (`mocks`, `core_if`, `usb`, `graphics`, `hal`, `storage`, `fuzz`, `security`, `special`, `wireless_net`, `misc_*`, `shared_libs_*`, `ereader`). |
| `fuzz_bench.zig` | Fuzz harness and benchmark wiring. |
| `shard.zig`, `affected.zig` | Deterministic sharding and affected-test planning (with unit tests; `zig build host-unit-tests`). |
| `print_file.zig` | Host tool behind `host-select-affected` and `host-list`; prints a file to stdout without `cat`. |

## Intentional Scope Boundaries

The following targets live outside the host suites:

- `test_reflow_v2`: `fw_layout`-backed reflow v2 host unit and golden parity suite (`fw_reflow_v2`, included in `apps` / `app_reflow`).
- `test_alphabet_soup_cli_*`: shell/CLI exit-code wrapper checks over the `alphabet_soup` executable.
- Per-library native Zig unit tests (`*_zig_tests`): owned by each library's `build.zig` and the root `zig build test-zig` step.