# mod_fault_m85

The negative Module Manager case on the RA8D2's Cortex-M85 (CPU0). The manager
loads `mod_fault_m33` in place from its own MRAM and starts it. That
module's start thread stores outside its MPU regions, so it takes MemManage. The
port's handler terminates only the module thread and calls the manager's fault
callback; the manager then ticks on and reports:

```
mod_fault_m85: module faulted, manager ran 10 more ticks PASS
```

It is `mod_fault_cpu1`'s check with the manager on CPU0 instead of CPU1, built the same way as `mod_manager_m85`:

- `src/main.zig`: `main`, `fw_rtos` application entry, the Module Manager thread
  (initialize, object pool, fault notify, in-place load, start) and the fault
  callback. The kernel uses `fw_rtos` M85 module-manager mode.
- `linker_append.ld`: `.fw_module` in MRAM, 1 KiB aligned, where the packed
  module sits.

Build with `zig build arm`, which emits `mod_fault_m85.elf`.
