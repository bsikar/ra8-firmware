# Hosted Architecture Backend

Design invariant: **MMU / Linux-class host execution is an architecture backend,
not a sibling tier.**

A hosted backend satisfies the same architecture contract as the Armv8-M
backend (`libs/core/fw_arch_armv8m/`) by delegating to host OS primitives. CPU idle
becomes a sleep, memory protection maps onto host virtual memory, block devices
and the console become host adapters (`libs/core/ra8_posix/`), and TrustZone / cache
leaves are disabled. Nothing above the arch tier changes: host execution
costs an adapter, not a separate framework.

## Current state in the pure-Zig tree

The host unit-test build replaces MCU MMIO with a fake peripheral map
(`tests/mocks/src/ra8_fake_mmap.zig` and `tests/mocks/src/ra8_fake_mmio.zig`),
runs the same pure-Zig driver logic that runs on target silicon, and reaches
storage and console through `libs/core/if/` and `libs/core/ra8_posix/` seams rather than
direct hardware registers.

Keeping platform selection at the package/backend boundary (`libs/core/fw_arch_armv8m/`
on bare-metal Armv8-M vs host mocks + `libs/core/ra8_posix/` on Linux/macOS host
builds) prevents host and target behavior from drifting through scattered
conditionals.

## Why arch backend vs `libs/core/ra8_posix/`

`libs/core/ra8_posix/` implements portable high-level I/O interfaces (`libs/core/if/`
filesystem and stream seams) over host POSIX file descriptors. Low-level
primitives -- startup, idle, barriers, atomics, SysTick/timebase, and fault
handling -- belong at the architecture tier (`libs/core/fw_arch_armv8m/` on Cortex-M,
host stubs in `tests/mocks/` on host). Keeping those two layers distinct avoids
mixing OS I/O adapters with CPU-core contracts.
