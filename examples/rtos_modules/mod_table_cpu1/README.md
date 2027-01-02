# mod_table_cpu1

CPU1, the RA8D2's Cortex-M33, runs the `fw_rtos` Module Manager and loads a
module that keeps addresses in its initialised data: a constant table of two
function pointers (`mod_table_m33`). The Cortex-M85 releases CPU1
and reports on the VCOM console once the module has reported ten values, each
one the value expected:

```
mod_table_cpu1: table returned 10 100 200 40000 PASS
```

The module starts a counter at five, doubles it on even steps and squares it
on odd ones, choosing the function from the table each time. It sends each
result through an `fw_rtos` queue it created, receives it back, and reports it
to the resident image as an application request. Those four are its first
four results.

The table is the point. A module is loaded wherever the manager finds room,
and a naive loader that only rebases the GOT and copies data byte for byte
would leave the table's two words holding link-time addresses. The Zig build
graph (`build/rtos_module_object.zig`) emits a rebase table for the module,
and its start-up rebases every data word that table names. A call through an
address that was
not rebased would not come back with these values.

- `src/main.zig`: the M85 application.
- `src/cpu1_main.zig`: CPU1's `fw_rtos` application entry, the Module Manager
  thread, and `fw_rtos` module application-request handler, which works each
  value out for itself and records whether the module's matched. The vector
  table, reset path and SysTick retune come from the `rtos_cpu1` glue; the
  kernel uses `fw_rtos` CPU1 module-manager mode.
- `src/shared.zig`: the shared-SRAM block at 0x2210_0000. It records the
  first manager step that failed, how many values were reported, how many
  were wrong, and the first four.
- `linker_script_cpu1.ld`: the board's M33 map plus `.fw_module`, where the
  packed module sits.

The module is `build/rtos_module_probes/table.zig`, built as
`mod_table_m33` and packed into `.fw_module` by the build graph. It is the
same source `zig build rtos-module-check` holds to the relocation check.

Build with `zig build arm`, which emits
`mod_table_cpu1.elf` (with CPU1's image embedded) and
`mod_table_cpu1_cpu1.elf`.

Not yet validated on physical hardware (verified in `ra8-emulator` EIL).
