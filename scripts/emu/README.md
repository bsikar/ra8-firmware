# scripts/emu

EIL is emulator-in-the-loop; HIL is hardware-in-the-loop. They run the **same
`.elf` against the same assertions**: there is no `eil.conf`, both suites parse
each app's `hil.conf` directly (`hil_conf_load` in `scripts/emu/eil_all.sh` and
the shared schema in `tools/ra8_emu_hil` / `scripts/hil/run_hil_suite.sh`).

**When they disagree, silicon wins.** The emulator is required to reproduce
actual RA8D2 behaviour including its bugs, so an EIL/HIL split is an emulator
modelling defect to fix -- never a reason to relax the assertion.
`tools/ra8_emu_hil` (`scripts/emu/ra8_emu_hil.sh`) keeps the `hil.conf` schema
in step across both corpora: HIL's app set must be a subset of EIL's, and every
`HIL_MODE` must be EIL-checkable. EIL legitimately runs a superset (the RA8P1
apps no bench can flash); HIL legitimately asserts modes EIL cannot (the USB
host-enumeration ones need a real peer).

The entry points here answer different questions:

| Script | Asks |
|---|---|
| `eil_all.sh` | does each app still satisfy its own `hil.conf` contract? |
| `matrix.sh` | does **every** example still build and boot at all? (breadth, ratcheted) |
| `smoke.sh` | do the curated display/UI apps still render correctly? (depth) |

An assertion about one app's behaviour belongs in that app's `hil.conf`, which
`eil_all.sh` then enforces on both sides. Reach for `matrix.sh` or `smoke.sh`
only when the question really is tree-wide breadth or curated render depth.

<!-- disambig
this: scripts/emu
that: scripts/hil
that: tools/ra8_emu_hil
symbol: hil_conf_load
symbol: hil_discover_apps
symbol: HIL_EMU_ARGS
files: examples/ek_ra8d2/hw_validated/hil/*/hil.conf = 186
files: scripts/emu/eil_all.sh = 1
files: scripts/emu/matrix.sh = 1
files: scripts/emu/smoke.sh = 1
-->
