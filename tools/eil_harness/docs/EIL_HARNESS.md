# `ra8_eil` Harness Architecture & CLI Guide

`tools/eil_harness/` is an isolated Zig `0.17.0` package that links `ra8-emulator`
directly in-process while keeping root `bsikar/ra8-firmware` builds (`zig build arm`,
`zig build test`) completely free of emulator or MCP dependencies.

## Build & Optimization Model

| Target | Default Optimize | Override | Purpose |
| --- | --- | --- | --- |
| `ra8_eil` harness | `ReleaseSafe` (`--release=safe`) | `--release=off` | Safety-checked supervisor, IPC, and assertions |
| `ra8` emulator module | `ReleaseFast` | `-Demu-optimize=ReleaseSafe\|Debug` | Full MIPS on PRs; UB/overflow checks on nightlies |
| `emu-cli-canary` | Matches `ra8` | `-Dbuild-cli=true` | Boot-checks `ra8_emulator` CLI on emulator bumps |

All targets compile with `.cpu_model = .baseline` for cross-VM cache portability.
`src/root.zig` enforces comptime diamond pointer identity across leaf packages
(`ra8_target_model == ra8.session.target_model.raw` and `fw_rpc == ra8.rpc.wire`).

## Execution Architecture

1. **Supervisor + Persistent `N`-Worker Pool (`supervisor.zig`, `ipc.zig`, `os_limits.zig`):**
   Spawns `N` persistent child processes (`ra8_eil --worker`) communicating over
   length-prefixed `fw_rpc.frame` pipes (4 MiB max payload). Each worker runs
   under OS memory caps (`RLIMIT_AS` 1 GiB default on Linux; Job Object
   `JOB_OBJECT_LIMIT_PROCESS_MEMORY` + `KILL_ON_JOB_CLOSE` on Windows), a 16 KiB
   stderr ring buffer, LPT scheduling from `.eil-timings.json`, and a two-stage
   watchdog (`SIGABRT` -> 250 ms -> `SIGKILL`) with automatic worker respawn.
2. **Direct In-Process Runner & CoW Fault Fan-Out (`runner.zig`, `hardware_truth.zig`):**
   Every ELF runs in a fresh `Harness`, `Session`, and leak-checked GPA across
   `ek-ra8d2`, `fpb-ra8e1`, `fpb-ra4t1`, and `ra8p1`. Baseline `EIL == HIL`
   checks run first; declarative `.eil.fault_scenarios` boot once to their
   checkpoint, capture a `GuestSnapshot`, and fan out with sub-millisecond CoW
   restores.
3. **Two-Pass Deterministic Forensics (`forensics.zig`, `reports.zig`):**
   Pass 1 runs with `history = null` (zero recording overhead). Failures trigger
   Pass 2 (`history_frames = 512`, `checkpoint_every = 16`, `traceRtos()`,
   `sampleStacks()`, 15 s cap, flagging `FLAKE` if Pass 2 passes) emitting
   `bundle.ra8bundle` (`<= 10 MiB`, max 5/job), `verdict.json`,
   `hardware_truth.json`, `uart.log`, `rtt.log`, `repro.ra8trace`, and PNGs.

## Suite Reports

Running with `--artifacts <dir>` writes:

- `eil-report.json` -- machine-readable case verdicts, instruction counts, and bundle paths
- `eil-junit.xml` -- JUnit XML test report
- `eil-results.sarif` -- SARIF 2.1.0 (`EIL001..EIL006`) for GitHub Code Scanning
- `eil-flakes.json` -- instability and quarantine candidates (`FLAKE`, `CRASH`, `TIMEOUT`)
- `step-summary.md` -- Markdown summary (also written to `$GITHUB_STEP_SUMMARY`)

## CLI Usage

```bash
# Run a manifest exported by ra8_verify
zig build --build-file tools/eil_harness/build.zig run -- \
  run --manifest zig-out/verify/manifest.json --board ek-ra8d2 \
  --artifacts zig-out/eil-artifacts --timings .eil-timings.json -j 4

# Ad-hoc single ELF with explicit SARIF and flake summary paths
./tools/eil_harness/zig-out/bin/ra8_eil run \
  --elf zig-out/arm/blink.elf --device ek-ra8d2 \
  --sarif zig-out/eil-results.sarif --flake-summary zig-out/eil-flakes.json

# Benchmark MIPS, CoW snapshot restore latency, and N-worker peak RSS
./tools/eil_harness/zig-out/bin/ra8_eil bench \
  --elf zig-out/arm/blink.elf --device ek-ra8d2 \
  --instructions 200000 --cow-iters 50 --workers 2 \
  --json zig-out/eil-bench.json
```
