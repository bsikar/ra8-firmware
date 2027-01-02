# mod_manager_cpu1

CPU1, the RA8D2's Cortex-M33, runs the `fw_rtos` Module Manager. It loads the
hello-world module (`mod_hello_m33`) in place from its own MRAM and
starts it. The Cortex-M85 releases CPU1 and reports on the VCOM console once
the module's start thread has run 10 times:

```
mod_manager_cpu1: module ran 10 times PASS
```

Everything is Zig:

- `src/main.zig`: the M85 application.
- `src/cpu1_main.zig`: CPU1's `fw_rtos` application entry and the Module Manager
  thread (initialize, object pool, in-place load, start). The vector table, reset path
  and SysTick retune come from the `rtos_cpu1` glue; the kernel is
  `fw_rtos` CPU1 module-manager mode.
- `src/shared.zig`: the shared-SRAM block at 0x2210_0000. It records the
  first manager step that failed and the module's run count.
- `linker_script_cpu1.ld`: the board's M33 map plus `.fw_module`, where the
  packed module sits.

The module is `examples/rtos_modules/mod_hello_m33/module_start.zig`,
built as `mod_hello_m33` and packed into `.fw_module` by the build graph.

Build with `zig build arm`, which emits
`mod_manager_cpu1.elf` (with CPU1's image embedded) and
`mod_manager_cpu1_cpu1.elf`.

Not yet validated on physical hardware (verified in `ra8-emulator` EIL).
