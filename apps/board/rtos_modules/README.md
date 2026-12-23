# RTOS module apps

Loadable `.fwapp` module apps and the resident manager/loader apps that verify,
admit, and run them on RA8 boards. Each app's own `README.md` carries its
board-specific run steps.

## Build, pack, and load

A module app never runs standalone: build the module binary, pack it into an
Ed25519-signed `.fwapp` (binary + preamble + manifest), then boot a resident
manager or loader that verifies the signature and capability grant (any declared
capability the host withholds is refused, never silently downgraded).

- **Build & pack:** `zig build arm -Dbuild-type=Release` builds the cross images
  and invokes `fw_app`'s `fwapp_pack` with the test key
  (`libs/fw_app/tools/test_key.zig`), installing `zig-out/arm/<module>.fwapp`
  beside the ELF.
- **Walkthrough & build-graph check:** `fwapp_setup_hello/setup_example.zig`
  shows the full pack/sign/verify/gate path in one file; the build graph's
  `tests/zig_build_graph/fwapp_pack.zig` (`add`, `addCheck`) admits
  `arm/mod_hello_m33.fwapp` and rejects tampered or truncated copies.

## Apps

| App | Kind | Load / Role |
| :--- | :--- | :--- |
| `fwapp_setup_hello/` | Setup | End-to-end pack, sign, verify, and gate walkthrough in one file |
| `mod_hello_m33/` | Module (CPU1) | Minimal hello-world module for CPU1 Module Managers |
| `mod_fault_m33/` | Module (CPU1) | Negative fault test: stores outside its MPU regions |
| `mod_table_m33/` | Module (CPU1) | Function-pointer table in data (source in `tests/zig_build_graph/rtos_module_probes/`) |
| `mod_rpc_m33/` | Module (CPU1) | Calls a resident-image service over `fw_rpc` (entry in `mod_rpc_cpu1/src/module_start.zig`) |
| `mod_tour_m33/` | Module (CPU1) | Syscall-tour module |
| `mod_helium_m85/` | Module (M85) | MVE module checking `Q0-Q7` and `VPR` across preemption |
| `mod_dual_mailbox/` | Module pair | M85 + CPU1 dual-core mailbox halves |
| `mod_translate_m33/` | Module (CPU1) | Translation shell (`display` + `storage`, no network; loaded by `examples/ra8p1_foundation/mod_manager_ra8p1`) |
| `mod_touch_led_m33/` | Module (CPU1) | Touch-to-LED demo (`display` + `led`, `0x9`): polls touch events and drives LED1 |
| `mod_manager_cpu1/` | Manager (CPU1) | In-place MRAM load of `mod_hello_m33` |
| `mod_fault_cpu1/` | Manager (CPU1) | Fault-handling path on `mod_fault_m33` |
| `mod_table_cpu1/` | Manager (CPU1) | Runs the table module |
| `mod_rpc_cpu1/` | Manager (CPU1) | Runs the `fw_rpc` module |
| `mod_reload_cpu1/` | Manager (CPU1) | Reload round trip on `mod_hello_m33` |
| `mod_manager_m85/` | Manager (M85) | In-place MRAM load on M85 |
| `mod_fault_m85/` | Manager (M85) | M85 fault-handling path |
| `mod_sd_hello_m85/` | Loader (M85) | Loads and runs `mod_hello_m33` and `mod_fault_m33` from micro-SD |
| `mod_sd_tour_m85/` | Loader (M85) | Loads and runs `mod_tour_m33` from micro-SD through `fw_app`'s gate |
| `mod_touch_led_m85/` | Manager (M85) | Admits `mod_touch_led_m33` (`display` + `led`), feeds GT911 touch events, drives LED1 |
