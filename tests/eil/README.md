# Tier-2 White-Box EIL & CoW Fuzz Regression Suites (`tests/eil/`)

Standalone Zig `0.17.0` package implementing RFC 0002 Rev 2 Section 3.3 (`RA8FW-1938`)
on top of the in-process `ra8` emulator library (`ra8.session.harness`,
`ra8.session.fuzz.snapshot.GuestSnapshot`, `ra8.session.board.faults.Faults`,
`ra8.snapshot.bundle`, and `ra8.session.fuzz.engine.Engine`).

## Package Layout

- `eil_kit.zig`: White-box helper library (`Fixture.open`, `runUntilEvent`,
  `captureCowCheckpoint`/`restoreCowCheckpoint`, `readSymbol`/`writeSymbol`,
  `setFault`/`clearFault`/`unplugSd`, `expectUartContains`, `hardwareTruth`,
  `expectZeroUnexpectedFaults`, `exportForensicBundle`, and `buildThumbElf`).
- `test_eil_rtos.zig`: `MSPLIM` hardware stack-limit trap, unprivileged MPU
  fault containment, stack high-water-mark sampling, and dual-core M85+M33 IPC
  CoW snapshot rollback.
- `test_eil_security.zig`: TrustZone attribution (`attribution = true`),
  SAU/MPU/POEG/ECC/WDT hardware-truth counter fidelity, and MRAM anti-rollback
  monotonicity across simulated cold resets.
- `test_eil_faults.zig`: Single-checkpoint CoW fan-out over I2C
  (`nack_every`, `bus_low`, `stretch_ns`), SPI (`garbage`, `disconnected`), and
  UART (`stuck`), mid-write SD card power-cut rollback, and deterministic
  `.ra8bundle` forensic capsule export on a synthetic failure.
- `test_fuzz_regress.zig`: Deterministic `ra8.session.fuzz.engine.Engine` +
  `CowSnapshot` + `EdgeBitmap` replay, multi-worker `EdgeBitmap` merge, and
  optional `tests/fuzz_corpora/` seed replay.

## Running Locally

```sh
cd tests/eil
zig build test
zig build test-eil-rtos
zig build test-eil-security
zig build test-eil-faults
zig build test-fuzz-regress
```

Local multi-repo development against sibling checkouts uses Zig `0.17.0`
`--fork=<path>` with zero `build.zig.zon` edits:

```sh
zig build test --fork=../../../ra8-emulator
```
