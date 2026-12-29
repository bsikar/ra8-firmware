#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""ngspice bench 4: PT1000 MAX31865, 0.5-4.5V pressure ADC, and dry-contact switches (RA8FW-2088).

Verifies:
1. PT1000 + MAX31865 R_REF = 4.02 kOhm sizing, linear ratiometric span (0..150 degC),
   < 0.25 mW RTD self-heating, and clean open/short fault levels
2. 0.5-4.5 V -> 3.3 V pressure divider (10k/20k 0.1%) + 100 nF RC anti-aliasing +
   BAT54S Schottky clamp protection against a 12 V wiring fault
3. Dry-contact Brew/Steam/Power switch RC debounce + ESD TVS clamping
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from spice_harness import OUT_DIR, find_ngspice, require_range, run_ngspice

_RTD_NETLIST = """* Bench 4A: PT1000 + MAX31865 R_REF = 4.02 kOhm
V_BIAS vbias 0 DC 2.0

R_REF0 vbias rtd0 4020
R_PT0 rtd0 0 1000.0
R_REF93 vbias rtd93 4020
R_PT93 rtd93 0 1358.3
R_REF150 vbias rtd150 4020
R_PT150 rtd150 0 1573.3
R_REF_OP vbias rtd_open 4020
R_PT_OP rtd_open 0 10Meg
R_REF_SH vbias rtd_short 4020
R_PT_SH rtd_short 0 1.0

.control
op
let ratio_0c = v(rtd0) / (v(vbias) - v(rtd0))
let ratio_93c = v(rtd93) / (v(vbias) - v(rtd93))
let ratio_150c = v(rtd150) / (v(vbias) - v(rtd150))
let p_rtd_93c_mw = 1000.0 * (v(rtd93) * v(rtd93)) / 1358.3
let v_open_frac = v(rtd_open) / v(vbias)
let v_short_frac = v(rtd_short) / v(vbias)
print ratio_0c ratio_93c ratio_150c p_rtd_93c_mw v_open_frac v_short_frac
quit
.endc
.end
"""

_PRESSURE_NETLIST = """* Bench 4B: 0.5-4.5V -> 3.3V Pressure Divider + BAT54S Clamp
.option reltol=1e-3 abstol=1e-9 vntol=1e-5

V_3V3 v33 0 DC 3.3
V_SENS sens_in 0 PWL(0 0.5 5m 0.5 5.1m 2.75 15m 2.75
+ 15.1m 4.5 25m 4.5 25.1m 12.0 35m 12.0)

R11 sens_in adc_in 10k
R12 adc_in 0 20k
C_FILT adc_in 0 100n IC=0.333

D_CLAMP_HI adc_in v33 D_BAT54
D_CLAMP_LO 0 adc_in D_BAT54
.model D_BAT54 D(IS=1e-7 N=1.05 RS=2.0)

.control
tran 20u 35m 0 20u uic
meas tran v_adc_0bar find v(adc_in) at=4.5m
meas tran v_adc_9bar find v(adc_in) at=14.5m
meas tran v_adc_16bar find v(adc_in) at=24.5m
meas tran v_adc_fault12v find v(adc_in) at=34.5m
quit
.endc
.end
"""

_PRESSURE_AC_NETLIST = """* Bench 4C: Pressure Divider + 100nF RC Anti-Aliasing AC Response
V_AC sens_in 0 DC 0 AC 1
R11 sens_in adc_in 10k
R12 adc_in 0 20k
C_FILT adc_in 0 100n

.control
ac dec 40 1 100k
meas ac gain_dc find vdb(adc_in) at=1
meas ac gain_10khz find vdb(adc_in) at=10k
quit
.endc
.end
"""

_SWITCH_NETLIST = """* Bench 4D: Dry-Contact Switch RC Debounce + PESD5V0S1BA ESD Clamp
.option reltol=1e-3 abstol=1e-9 vntol=1e-5

V_3V3 v33 0 DC 3.3
V_SW sw_pad 0 PWL(0 3.3 5m 3.3 5.02m 0 5.18m 0 5.20m 3.3
+ 10m 3.3 10.02m 0 16m 0 16.02m 3.3
+ 20m 3.3 20.01m 15.0 20.05m 15.0 20.06m 3.3 25m 3.3)
R_SRC sw_pad sw_node 100

B_TVS sw_node 0 I = (V(sw_node) > 5.5) ? (V(sw_node) - 5.5) / 1.0 :
+ ((V(sw_node) < -0.7) ? (V(sw_node) + 0.7) / 1.0 : 0.0)
R_PU v33 sw_node 10k
R_SER sw_node mcu_gpio 1k
C_DEB mcu_gpio 0 100n IC=3.3
D_MCU_HI mcu_gpio v33 D_ESD
.model D_ESD D(IS=1e-8 N=1.1 RS=5.0)

.control
tran 5u 25m 0 5u uic
meas tran v_bounce_min min v(mcu_gpio) from=5m to=6m
meas tran v_closed_v find v(mcu_gpio) at=15m
meas tran v_esd_gpio_pk max v(mcu_gpio) from=19.9m to=21m
quit
.endc
.end
"""


def run_bench(ngspice_bin: str | None = None, out_dir: Path = OUT_DIR) -> dict[str, object]:
    """Execute PT1000 RTD, pressure ADC, and dry-contact switch SPICE benches."""
    bin_path = ngspice_bin or find_ngspice()
    rtd = run_ngspice(bin_path, "bench_sensors_rtd.cir", _RTD_NETLIST, out_dir=out_dir)
    pres = run_ngspice(bin_path, "bench_sensors_pressure.cir", _PRESSURE_NETLIST, out_dir=out_dir)
    pres_ac = run_ngspice(
        bin_path, "bench_sensors_pressure_ac.cir", _PRESSURE_AC_NETLIST, out_dir=out_dir
    )
    sw = run_ngspice(bin_path, "bench_sensors_switch.cir", _SWITCH_NETLIST, out_dir=out_dir)

    atten_10k_db = pres_ac["gain_dc"] - pres_ac["gain_10khz"]

    checks: list[dict[str, object]] = []
    require_range(checks, "pt1000_ratio_0c", rtd["ratio_0c"], (0.245, 0.252), "ratio")
    require_range(checks, "pt1000_ratio_93c", rtd["ratio_93c"], (0.334, 0.342), "ratio")
    require_range(checks, "pt1000_ratio_150c", rtd["ratio_150c"], (0.388, 0.395), "ratio")
    require_range(checks, "pt1000_self_heating_mw", rtd["p_rtd_93c_mw"], (0.0, 0.25), "mW")
    require_range(checks, "pt1000_open_fault_frac", rtd["v_open_frac"], (0.90, 1.01), "ratio")
    require_range(checks, "pt1000_short_fault_frac", rtd["v_short_frac"], (0.0, 0.01), "ratio")
    require_range(checks, "pressure_adc_0bar_v", pres["v_adc_0bar"], (0.32, 0.35), "V")
    require_range(checks, "pressure_adc_9bar_v", pres["v_adc_9bar"], (1.80, 1.87), "V")
    require_range(checks, "pressure_adc_16bar_v", pres["v_adc_16bar"], (2.95, 3.05), "V")
    require_range(checks, "pressure_12v_fault_clamp_v", pres["v_adc_fault12v"], (3.30, 3.70), "V")
    require_range(checks, "pressure_lpf_10khz_atten_db", atten_10k_db, (28.0, 45.0), "dB")
    require_range(checks, "switch_bounce_reject_min_v", sw["v_bounce_min"], (0.70, 3.35), "V")
    require_range(checks, "switch_closed_low_v", sw["v_closed_v"], (0.0, 0.35), "V")
    require_range(checks, "switch_esd_gpio_clamp_v", sw["v_esd_gpio_pk"], (3.20, 4.10), "V")

    return {
        "bench": "sensors",
        "passed": all(bool(c["passed"]) for c in checks),
        "checks": checks,
    }


if __name__ == "__main__":
    result = run_bench()
    print(json.dumps(result, indent=2))
    sys.exit(0 if result["passed"] else 1)
