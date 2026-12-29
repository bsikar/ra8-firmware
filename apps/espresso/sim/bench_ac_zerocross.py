#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""ngspice bench 1: H11AA1 120 V / 60 Hz zero-cross detector (RA8FW-2088).

Verifies:
- 2x 33 kOhm 1 W flameproof dropper resistor RMS power dissipation (< 0.25 W each)
- Peak anti-parallel LED current (1.5 mA .. 4.0 mA)
- Zero-cross pulse width (0.3 ms .. 2.2 ms) and phase delay (< 0.35 ms)
- Clean 3.3 V logic swing for RA8D2 IRQ0 capture
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from spice_harness import OUT_DIR, find_ngspice, require_range, run_ngspice

_ZC_NETLIST = """* Bench 1: H11AA1 120 Vrms / 60 Hz Zero-Cross (2x 33k 1W)
.option reltol=1e-3 abstol=1e-9 vntol=1e-5

V_AC ac_l 0 SIN(0 169.7056 60)
R1 ac_l led_a 33k
R2 led_b 0 33k

D_LED1 led_a led_b D_H11_LED
D_LED2 led_b led_a D_H11_LED
.model D_H11_LED D(IS=1e-12 N=1.8 RS=12)

V_3V3 v33 0 DC 3.3
R_PU v33 zc_out 10k
C_FILT zc_out 0 1n IC=3.3
B_PHOTO zc_out 0 I = min(0.60 * abs(V(ac_l, led_a) / 33000.0),
+ max(0.0, V(zc_out) - 0.12) / 50.0)

B_PR1 pr1 0 V = (V(ac_l, led_a) * V(ac_l, led_a)) / 33000.0
B_PR2 pr2 0 V = (V(led_b) * V(led_b)) / 33000.0
B_ILED iled 0 V = abs(V(ac_l, led_a)) / 33000.0

.control
tran 10u 40m 0 10u uic
meas tran v_ac_rms rms v(ac_l) from=16.6667m to=33.3333m
meas tran p_r1_avg avg v(pr1) from=16.6667m to=33.3333m
meas tran p_r2_avg avg v(pr2) from=16.6667m to=33.3333m
meas tran i_led_pk max v(iled) from=16.6667m to=33.3333m
meas tran v_zc_hi max v(zc_out) from=15m to=20m
meas tran v_zc_lo min v(zc_out) from=18m to=23m
meas tran t_rise when v(zc_out)=1.65 rise=1 td=14m
meas tran t_fall when v(zc_out)=1.65 fall=1 td=16m
quit
.endc
.end
"""


def run_bench(ngspice_bin: str | None = None, out_dir: Path = OUT_DIR) -> dict[str, object]:
    """Execute the H11AA1 zero-cross SPICE bench and evaluate pass criteria."""
    bin_path = ngspice_bin or find_ngspice()
    meas = run_ngspice(bin_path, "bench_ac_zerocross.cir", _ZC_NETLIST, out_dir=out_dir)

    pw_ms = (meas["t_fall"] - meas["t_rise"]) * 1000.0
    center_ms = 0.5 * (meas["t_rise"] + meas["t_fall"]) * 1000.0
    true_zc_ms = 1000.0 / 60.0
    phase_delay_ms = abs(center_ms - true_zc_ms)
    i_led_ma = meas["i_led_pk"] * 1000.0

    checks: list[dict[str, object]] = []
    require_range(checks, "mains_rms_v", meas["v_ac_rms"], (118.0, 122.0), "Vrms")
    require_range(checks, "r1_33k_power_w", meas["p_r1_avg"], (0.08, 0.25), "W")
    require_range(checks, "r2_33k_power_w", meas["p_r2_avg"], (0.08, 0.25), "W")
    require_range(checks, "h11aa1_led_peak_ma", i_led_ma, (1.5, 4.0), "mA")
    require_range(checks, "zc_pulse_width_ms", pw_ms, (0.30, 2.20), "ms")
    require_range(checks, "zc_phase_delay_ms", phase_delay_ms, (0.0, 0.35), "ms")
    require_range(checks, "zc_logic_high_v", meas["v_zc_hi"], (2.90, 3.35), "V")
    require_range(checks, "zc_logic_low_v", meas["v_zc_lo"], (0.0, 0.40), "V")

    return {
        "bench": "ac_zerocross",
        "passed": all(bool(c["passed"]) for c in checks),
        "checks": checks,
    }


if __name__ == "__main__":
    result = run_bench()
    print(json.dumps(result, indent=2))
    sys.exit(0 if result["passed"] else 1)
