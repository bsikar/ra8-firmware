# examples/

Per-library demos that double as hardware-in-the-loop vehicles. Every app keeps
Zig sources under `src/` and its manifest (`app.zon`), optional linker
override, docs, and assets at the app root; boot code and linker scripts default
to the board layer. From the repo root, use `just apps::example::list`,
`just apps::build <appname>`, and `just apps::emulator::only <appname>`.

Directories group apps by target board (with per-app `verify.zon` manifests
declaring EIL/HIL verification lanes and oracles):

| Directory | Count | Scope |
| :--- | ---: | :--- |
| [`ek_ra8d2/`](ek_ra8d2/README.md) | 246 | Flattened stock EK-RA8D2 (Cortex-M85 + Cortex-M33) examples and HIL/EIL apps. |
| [`fpb_ra8e1/`](fpb_ra8e1/) | 18 | FPB-RA8E1 (Cortex-M85) bring-up and HIL examples. |
| [`fpb_ra4t1/`](fpb_ra4t1/) | 18 | FPB-RA4T1 (Cortex-M33) bring-up and HIL examples. |
| [`ra8p1_foundation/`](ra8p1_foundation/README.md) | 18 | Emulated RA8P1 bring-up, dual-core IPC, and Ethos-U55 NPU / MVE examples. |
| [`rtos_modules/`](rtos_modules/README.md) | 18 | Loadable `.fwapp` RTOS module examples (M85 and CPU1). |
| **Total** | **318** | Manifest-discovered across all five directories. |

Discovery is manifest-driven via each app's `app.zon` and `verify.zon`.
