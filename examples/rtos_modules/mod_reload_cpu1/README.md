# mod_reload_cpu1

CPU1, the RA8D2's Cortex-M33, runs the `fw_rtos` Module Manager through a
full load/start/stop/unload/reload round trip.
It loads the hello-world module (`mod_hello_m33`) in place from its own MRAM
and starts it. Once the start thread has run 10 times it stops and unloads the
module, then loads and starts it again from the same blob. The Cortex-M85
releases CPU1 and reports on the VCOM console once the second load's start
thread has run 10 times:

```
mod_reload_cpu1: module loaded 2 times, ran 10 times each PASS
```

This shows that unload leaves the manager in a state a second load succeeds
from (the firmware half of the emulator's second-load check).

Everything is Zig:

- `src/main.zig`: the M85 application.
- `src/cpu1_main.zig`: CPU1's `fw_rtos` application entry and the Module Manager
  thread (initialize, object pool, then load, start, stop, unload, load,
  start). The vector table, reset path and SysTick retune come from the
  `rtos_cpu1` glue; the kernel uses `fw_rtos` CPU1 module-manager mode.
- `src/shared.zig`: the shared-SRAM block at 0x2210_0000. It records the
  first manager step that failed, the round (1 or 2) and that round's run
  count.
- `linker_script_cpu1.ld`: the board's M33 map plus `.fw_module`, where the
  packed module sits.

It is `mod_manager_cpu1` plus the stop/unload/reload steps.
Build with `zig build arm`, which emits `mod_reload_cpu1.elf` (with CPU1's image embedded) and
`mod_reload_cpu1_cpu1.elf`.

Not yet validated on physical hardware (verified in `ra8-emulator` EIL).
