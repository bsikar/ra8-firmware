# rtos_cpu1

CPU1, the RA8D2's Cortex-M33, runs the `fw_rtos` kernel with one thread. The
Cortex-M85 releases it and reports on the VCOM console once CPU1's kernel has
ticked 10 times:

```
rtos_cpu1: 10 ticks PASS
```

Both halves are Zig:

- `src/main.zig`: the M85 application (`CrossApp.zig_main`).
- `src/cpu1_main.zig`: CPU1's `fw_rtos` kernel startup and its thread. The
  vector table, reset path and SysTick retune come from
  `libs/os/fw_rtos/`.
- `src/shared.zig`: the shared-SRAM block at 0x2210_0000.

This is a Zig-entry app, so it exists only in the Zig build graph. `zig build arm` emits
`rtos_cpu1.elf` (with CPU1's image embedded) and `rtos_cpu1_cpu1.elf`.

Not yet validated on physical hardware (verified in `ra8-emulator` EIL).
