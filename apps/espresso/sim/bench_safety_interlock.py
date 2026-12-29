#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""ngspice bench 3: TPS3823 watchdog + 10k pull-downs HV_EN safety interlock (RA8FW-2088).

Verifies:
- MCU hang: TPS3823 asserts ~RESET low, cutting HV_EN rail to 16 A safety relay,
  all optotriacs, and optional BLDC header within < 200 ms (actual < 20 ms)
- 3.3 V brownout (< 2.93 V threshold): TPS3823 cuts HV_EN cleanly within < 200 ms
- Flyback diode clamps 16 A safety relay coil inductive kick safely
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from spice_harness import OUT_DIR, find_ngspice, require_range, run_ngspice

_HANG_NETLIST = """* Bench 3A: TPS3823 Watchdog Timeout -> HV_EN Cutoff
.option reltol=1e-3 abstol=1e-9 vntol=1e-5

V_5V v5 0 DC 5.0
V_RST wdt_rst_n 0 PWL(0 3.3 15m 3.3 15.05m 0 60m 0)
R_PD_RST wdt_rst_n 0 10k

S_HVEN v5 hv_en wdt_rst_n 0 SW_PMOS
.model SW_PMOS SW(Vt=2.0 Vh=0.1 Ron=0.08 Roff=10Meg)
R_PD_HVEN hv_en 0 10k
C_HVEN hv_en 0 10u IC=5.0

R_COIL hv_en coil_mid 62.5
L_COIL coil_mid coil_lo 50m IC=0.08
V_SENSE_RLY coil_lo 0 DC 0
D_FLY 0 hv_en D_FLYBACK
.model D_FLYBACK D(IS=1e-9 N=1.5 RS=0.5)

R_OPTO1 hv_en opto1_a 330
D_OPTO1 opto1_a 0 D_LED
R_OPTO2 hv_en opto2_a 330
D_OPTO2 opto2_a 0 D_LED
.model D_LED D(IS=1e-12 N=1.8 RS=5)

R_BLDC_SER hv_en bldc_en 1k
R_BLDC_PD bldc_en 0 10k

.control
tran 50u 60m 0 50u uic
meas tran v_hven_on find v(hv_en) at=10m
meas tran t_hven_off when v(hv_en)=0.3 fall=1 td=15m
meas tran v_hven_final find v(hv_en) at=55m
meas tran i_rly_off find i(v_sense_rly) at=55m
meas tran v_bldc_off find v(bldc_en) at=55m
meas tran v_hven_min min v(hv_en) from=15m to=60m
quit
.endc
.end
"""

_BROWNOUT_NETLIST = """* Bench 3B: 3.3 V MCU Brownout (< 2.93 V TPS3823-33) -> HV_EN Cutoff
.option reltol=1e-3 abstol=1e-9 vntol=1e-5

V_5V v5 0 DC 5.0
V_3V3 v33 0 PWL(0 3.3 10m 3.3 20m 2.4 50m 2.4)
B_TPS wdt_rst_n 0 V = (V(v33) > 2.93) ? V(v33) : 0.0
R_PD_RST wdt_rst_n 0 10k

S_HVEN v5 hv_en wdt_rst_n 0 SW_PMOS
.model SW_PMOS SW(Vt=2.0 Vh=0.1 Ron=0.08 Roff=10Meg)
R_PD_HVEN hv_en 0 10k
C_HVEN hv_en 0 10u IC=5.0
R_LOAD hv_en 0 50

.control
tran 50u 50m 0 50u uic
meas tran t_bo_trip when v(v33)=2.93 fall=1 td=5m
meas tran t_bo_off when v(hv_en)=0.3 fall=1 td=10m
meas tran v_bo_final find v(hv_en) at=45m
quit
.endc
.end
"""


def run_bench(ngspice_bin: str | None = None, out_dir: Path = OUT_DIR) -> dict[str, object]:
    """Execute TPS3823 hang and brownout interlock SPICE benches."""
    bin_path = ngspice_bin or find_ngspice()
    hang = run_ngspice(bin_path, "bench_safety_interlock_hang.cir", _HANG_NETLIST, out_dir=out_dir)
    bo = run_ngspice(
        bin_path, "bench_safety_interlock_brownout.cir", _BROWNOUT_NETLIST, out_dir=out_dir
    )

    hang_cutoff_ms = (hang["t_hven_off"] - 0.015) * 1000.0
    bo_cutoff_ms = (bo["t_bo_off"] - bo["t_bo_trip"]) * 1000.0
    i_rly_off_ma = abs(hang["i_rly_off"]) * 1000.0

    checks: list[dict[str, object]] = []
    require_range(checks, "hv_en_nominal_on_v", hang["v_hven_on"], (4.70, 5.05), "V")
    require_range(checks, "hang_cutoff_time_ms", hang_cutoff_ms, (0.0, 200.0), "ms")
    require_range(checks, "hang_final_hv_en_v", hang["v_hven_final"], (-0.1, 0.20), "V")
    require_range(checks, "hang_relay_off_ma", i_rly_off_ma, (0.0, 0.50), "mA")
    require_range(checks, "hang_bldc_en_off_v", hang["v_bldc_off"], (-0.1, 0.20), "V")
    require_range(checks, "flyback_undershoot_v", hang["v_hven_min"], (-1.5, 0.5), "V")
    require_range(checks, "brownout_cutoff_time_ms", bo_cutoff_ms, (0.0, 200.0), "ms")
    require_range(checks, "brownout_final_hv_en_v", bo["v_bo_final"], (-0.1, 0.20), "V")

    return {
        "bench": "safety_interlock",
        "passed": all(bool(c["passed"]) for c in checks),
        "checks": checks,
    }


if __name__ == "__main__":
    result = run_bench()
    print(json.dumps(result, indent=2))
    sys.exit(0 if result["passed"] else 1)
