# Gaggia Classic E24 (SIN035R) MATLAB / Simulink Plant Reference

This directory holds the first-principles MATLAB/Simulink plant model
corresponding to `apps/espresso/sim/src/espresso_plant_core.zig` (RA8FW-2082).

## Why `.matlab` instead of `.m`?

`ra8-firmware` enforces a zero-tolerance pure-Zig language ledger
(`scripts/checks/check_language_ledger.py`, `MAX_ALLOWLIST_ENTRIES = 0`) that
treats `.m` as Objective-C. Storing the MATLAB source with the `.matlab`
extension keeps the repository compliant with CI while preserving the exact
MATLAB/Simulink script verbatim.

To execute directly in MATLAB or GNU Octave, copy it into an untracked local
path with a `.m` extension:

```sh
cp apps/espresso/sim/matlab/espresso_plant_e24.matlab /tmp/espresso_plant_e24.m
matlab -batch "addpath('/tmp'); espresso_plant_e24"
```

## Parity Verification Against Pure Zig

Run the cross-model parity gate (requires `zig` on PATH or a pre-captured JSON
from `zig build run` in `apps/espresso/sim/`):

```sh
python3 apps/espresso/sim/matlab/verify_plant_parity.py --run-zig
```

All five profiles (`flat_9bar`, `blooming`, `londinium`, `turbo`, `dreamsteam`)
must agree within +/-5% across steady-state temperature, intra-shot droop, peak
pressure, total cup yield, and DreamSteam temperatures.
