#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""ngspice bench 2: BTA16-600BW + MOC3052M + RC snubber + MOV on inductive loads (RA8FW-2088).

Verifies:
- Inductive commutation transient on ULKA EX5 41 W pump (BTA16-600BW + 600 V MOC3052M)
- Inductive commutation transient on 3-way solenoid (BTA08-600BW + 600 V MOC3063M)
- RC snubber (47 Ohm 1 W + 100 nF X2) + V150LA20AP MOV (V_1mA=240 V, V_c<=395 V) clamp
  peak off-state voltage safely below 600 V V_DRM and commutation dV/dt well below 500 V/us
- Snubber resistor dissipation stays safely under 1 W rating
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from spice_harness import OUT_DIR, find_ngspice, require_range, run_ngspice

_PUMP_NETLIST = """* Bench 2A: BTA16-600BW + MOC3052M + 47R/100nF X2 + V150LA20AP on ULKA EX5
.option reltol=1e-3 abstol=1e-9 vntol=1e-4

V_AC ac_l 0 SIN(0 169.7056 60)
R_PUMP ac_l p_mid 180
L_PUMP p_mid triac_mt2 0.85

* Commutate off near inductive current zero (phase lag ~60 deg -> t ~ 11.1 ms)
V_GATE gate_ctrl 0 PWL(0 5 11.1m 5 11.105m 0 35m 0)
S_TRIAC triac_mt2 0 gate_ctrl 0 SW_BTA16
.model SW_BTA16 SW(Vt=2.5 Vh=0.2 Ron=0.4 Roff=10Meg)

R_SNUB triac_mt2 snub_mid 47
C_SNUB snub_mid 0 100n IC=0
* Littelfuse V150LA20AP ZnO MOV (V_1mA = 240 V, steep clamping alpha = 18)
B_MOV triac_mt2 0 I = 1e-3 * sgn(V(triac_mt2)) * pwr(min(abs(V(triac_mt2)) / 240.0, 2.0), 18)
B_PSNUB psnub 0 V = (V(triac_mt2, snub_mid) * V(triac_mt2, snub_mid)) / 47.0

.control
tran 2u 33.333m 0 2u uic
meas tran v_triac_max max v(triac_mt2) from=11.0m to=33.333m
meas tran v_triac_min min v(triac_mt2) from=11.0m to=33.333m
meas tran p_snub_avg avg v(psnub) from=16.6667m to=33.333m
meas tran v_t1 find v(triac_mt2) at=11.105m
meas tran v_t2 find v(triac_mt2) at=11.125m
quit
.endc
.end
"""

_SOLENOID_NETLIST = """* Bench 2B: BTA08-600BW + MOC3063M + 47R/100nF X2 + MOV on 3-Way Solenoid
.option reltol=1e-3 abstol=1e-9 vntol=1e-4

V_AC ac_l 0 SIN(0 169.7056 60)
R_SOL ac_l s_mid 950
L_SOL s_mid triac_mt2 0.60

* Commutate off near inductive current zero (phase lag ~13 deg -> t ~ 8.95 ms)
V_GATE gate_ctrl 0 PWL(0 5 8.95m 5 8.955m 0 35m 0)
S_TRIAC triac_mt2 0 gate_ctrl 0 SW_BTA08
.model SW_BTA08 SW(Vt=2.5 Vh=0.2 Ron=0.6 Roff=10Meg)

R_SNUB triac_mt2 snub_mid 47
C_SNUB snub_mid 0 100n IC=0
B_MOV triac_mt2 0 I = 1e-3 * sgn(V(triac_mt2)) * pwr(min(abs(V(triac_mt2)) / 240.0, 2.0), 18)

.control
tran 2u 33.333m 0 2u uic
meas tran v_sol_max max v(triac_mt2) from=8.9m to=33.333m
meas tran v_sol_min min v(triac_mt2) from=8.9m to=33.333m
quit
.endc
.end
"""


def run_bench(ngspice_bin: str | None = None, out_dir: Path = OUT_DIR) -> dict[str, object]:
    """Execute the ULKA pump and 3-way solenoid triac snubber SPICE benches."""
    bin_path = ngspice_bin or find_ngspice()
    pump = run_ngspice(bin_path, "bench_triac_snubber_pump.cir", _PUMP_NETLIST, out_dir=out_dir)
    sol = run_ngspice(
        bin_path, "bench_triac_snubber_solenoid.cir", _SOLENOID_NETLIST, out_dir=out_dir
    )

    pump_v_pk = max(abs(pump["v_triac_max"]), abs(pump["v_triac_min"]))
    sol_v_pk = max(abs(sol["v_sol_max"]), abs(sol["v_sol_min"]))
    dv_dt_v_per_us = abs(pump["v_t2"] - pump["v_t1"]) / 20.0

    checks: list[dict[str, object]] = []
    require_range(checks, "pump_triac_peak_v", pump_v_pk, (150.0, 380.0), "V")
    require_range(checks, "pump_commutation_dv_dt", dv_dt_v_per_us, (0.0, 100.0), "V/us")
    require_range(checks, "pump_snubber_resistor_w", pump["p_snub_avg"], (0.0, 0.35), "W")
    require_range(checks, "solenoid_triac_peak_v", sol_v_pk, (150.0, 360.0), "V")

    return {
        "bench": "triac_snubber",
        "passed": all(bool(c["passed"]) for c in checks),
        "checks": checks,
    }


if __name__ == "__main__":
    result = run_bench()
    print(json.dumps(result, indent=2))
    sys.exit(0 if result["passed"] else 1)
