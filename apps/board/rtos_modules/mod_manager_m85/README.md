# mod_manager_m85

The RA8D2's Cortex-M85 (CPU0) runs the `fw_rtos` Module Manager. It loads the
hello-world module (`mod_hello_m33`) in place from its own MRAM,
starts it, and reports on the VCOM console once the module's start thread has
run 10 times:

```
mod_manager_m85: module ran 10 times PASS
```

Everything is Zig:

- `src/main.zig`: `main`, `tx_application_define` and the Module Manager
  thread (initialize, object pool, in-place load, start). The kernel uses
  `fw_rtos` module-manager mode (`threadx_m85_modules`, with the dual-core
  scheduler and MPU budget).
- `linker_append.ld`: `.txm_module` in MRAM, 1 KiB aligned, where the packed
  module sits.

The module is the same blob `mod_manager_cpu1` loads on CPU1, built as
`mod_hello_m33` and packed into `.txm_module` by the build graph. There is no
CPU1 image.

Build with `zig build arm`, which emits
`mod_manager_m85.elf`.

Not yet validated on hardware, hence `hw_pending`.
