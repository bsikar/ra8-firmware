# ThreadX module apps

Loadable `.ra8app` module apps and the resident manager/loader apps that verify,
admit, and run them on RA8 boards. Each app's own `README.md` carries its
board-specific run steps.

## Build, pack, and load

A module app never runs standalone: build the module binary, pack it into an
Ed25519-signed `.ra8app` (binary + preamble + manifest), then boot a resident
manager or loader that verifies the signature and capability grant (any declared
capability the host withholds is refused, never silently downgraded).

- **Build & pack:** `zig build arm -Dbuild-type=Release` builds the cross images
  and invokes `fw_app`'s `ra8app_pack` with the test key
  (`libs/fw_app/tools/test_key.zig`), installing `zig-out/arm/<module>.ra8app`
  beside the ELF.
- **Walkthrough & build-graph check:** `ra8app_setup_hello/setup_example.zig`
  shows the full pack/sign/verify/gate path in one file; the build graph's
  `tests/zig_build_graph/txm_ra8app.zig` (`add`, `addCheck`) admits
  `arm/txm_hello_m33.ra8app` and rejects tampered or truncated copies.

## Apps

| App | Kind | Load / Role |
| :--- | :--- | :--- |
| `ra8app_setup_hello/` | Setup | End-to-end pack, sign, verify, and gate walkthrough in one file |
| `txm_hello_m33/` | Module (CPU1) | Minimal hello-world module for CPU1 Module Managers |
| `txm_fault_m33/` | Module (CPU1) | Negative fault test: stores outside its MPU regions |
| `txm_table_m33/` | Module (CPU1) | Function-pointer table in data (source in `tests/zig_build_graph/txm_module_probes/`) |
| `txm_rpc_m33/` | Module (CPU1) | Calls a resident-image service over `fw_rpc` (entry in `txm_rpc_cpu1/src/module_start.zig`) |
| `txm_tour_m33/` | Module (CPU1) | Syscall-tour module |
| `txm_helium_m85/` | Module (M85) | MVE module checking `Q0-Q7` and `VPR` across preemption |
| `txm_dual_mailbox/` | Module pair | M85 + CPU1 dual-core mailbox halves |
| `txm_translate_m33/` | Module (CPU1) | Translation shell (`display` + `storage`, no network; loaded by `examples/ra8p1_foundation/txm_manager_ra8p1`) |
| `txm_touch_led_m33/` | Module (CPU1) | Touch-to-LED demo (`display` + `led`, `0x9`): polls touch events and drives LED1 |
| `txm_manager_cpu1/` | Manager (CPU1) | In-place MRAM load of `txm_hello_m33` |
| `txm_fault_cpu1/` | Manager (CPU1) | Fault-handling path on `txm_fault_m33` |
| `txm_table_cpu1/` | Manager (CPU1) | Runs the table module |
| `txm_rpc_cpu1/` | Manager (CPU1) | Runs the `fw_rpc` module |
| `txm_reload_cpu1/` | Manager (CPU1) | Reload round trip on `txm_hello_m33` |
| `txm_manager_m85/` | Manager (M85) | In-place MRAM load on M85 |
| `txm_fault_m85/` | Manager (M85) | M85 fault-handling path |
| `txm_sd_hello_m85/` | Loader (M85) | Loads and runs `txm_hello_m33` and `txm_fault_m33` from micro-SD |
| `txm_sd_tour_m85/` | Loader (M85) | Loads and runs `txm_tour_m33` from micro-SD through `fw_app`'s gate |
| `txm_touch_led_m85/` | Manager (M85) | Admits `txm_touch_led_m33` (`display` + `led`), feeds GT911 touch events, drives LED1 |
