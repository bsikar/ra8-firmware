# examples/

Per-library demos that double as hardware-in-the-loop vehicles. Every app keeps
pure-Zig sources under `src/` and its manifest (`app.zon`), optional linker
override, docs, and assets at the app root; boot code and linker scripts default
to the board layer. From the repo root, use `just apps::example::list`,
`just apps::build <appname>`, and `just apps::emulator::run <appname>`.

Directories group apps by target board and verification status:

| Tier | Scope |
| :--- | :--- |
| [`ek_ra8d2/`](ek_ra8d2/README.md) | Stock EK-RA8D2 apps, split by hardware sign-off status (`hw_validated/`, `hw_pending/`, `hil_needs_revalidation/`). |
| [`fpb_ra8e1/`](fpb_ra8e1/) | FPB-RA8E1 (Cortex-M85) bring-up and HIL examples. |
| [`fpb_ra4t1/`](fpb_ra4t1/) | FPB-RA4T1 (Cortex-M33) bring-up and HIL examples. |
| [`ra8p1_foundation/`](ra8p1_foundation/README.md) | Emulated RA8P1 bring-up, dual-core IPC, and Ethos-U55 NPU / MVE examples. |

Discovery is filesystem-driven: moving an app across tiers is a `git mv` and
does not change its build-target name.
