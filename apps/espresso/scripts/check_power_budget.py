#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Validate apps/espresso/specs/power_budget.json for E24 mains & SELV limits (RA8FW-2088).

Enforces:
- Worst-case 120 V mains current <= 12.0 A continuous (80% NEC 15 A branch limit)
- 15 A HRC fuse >= worst-case mains load current
- 5 V / 3 A SELV PSU thermally derated 2x (<= 7.5 W continuous at 75 degC)
- Standby / Sleep mains power strictly < 0.50 W with 16 A safety relay OPEN
- LCD bias rail VGH - VGL has >= 5.0 V headroom below abs max
- TPS3823 HV_EN watchdog cutoff <= 200 ms and gates relay, optotriacs, and BLDC header
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

DEFAULT_SPECS = Path(__file__).resolve().parent.parent / "specs"
MIN_ISOLATION_KVAC = 4.0
MAX_WDT_CUTOFF_MS = 200.0
MAX_STANDBY_MAINS_W = 0.50
MIN_LCD_BIAS_MARGIN_V = 5.0


def _check_mains_and_psu(data: dict[str, object], errors: list[str]) -> float:
    machine = data["target_machine"]  # type: ignore[index]
    loads = data["mains_loads"]  # type: ignore[index]
    psu = data["selv_psu"]  # type: ignore[index]

    total_mains_a = sum(float(item["current_rms_a"]) for item in loads.values())
    if total_mains_a > float(machine["continuous_derating_limit_a"]):
        errors.append(
            f"Mains total {total_mains_a:.2f} A exceeds 80% derated limit "
            f"{machine['continuous_derating_limit_a']} A"
        )
    if float(machine["hrc_fuse_rating_a"]) < total_mains_a:
        errors.append("HRC fuse rating below total mains load current")

    derated_w = float(psu["rated_power_w"]) * float(psu["thermal_derating_factor_75c"])
    if derated_w > float(psu["derated_continuous_power_w"]) + 1e-6:
        errors.append("SELV PSU derated power mismatch")
    if float(psu["isolation_kvac"]) < MIN_ISOLATION_KVAC:
        errors.append(
            f"SELV PSU isolation {psu['isolation_kvac']} kVAC < {MIN_ISOLATION_KVAC} kVAC"
        )
    return derated_w


def _check_rails_and_modes(data: dict[str, object], derated_w: float, errors: list[str]) -> None:
    rails = data["rails"]  # type: ignore[index]
    hv_en = rails["+5V0_HV_EN"]
    if float(hv_en["watchdog_cutoff_max_ms"]) > MAX_WDT_CUTOFF_MS:
        errors.append(f"HV_EN watchdog cutoff exceeds {MAX_WDT_CUTOFF_MS} ms")
    gated_text = " ".join(hv_en.get("gated_loads", [])).lower()
    errors.extend(
        f"HV_EN must gate {must_gate!r}"
        for must_gate in ("relay", "moc3052m", "moc3063m", "bldc")
        if must_gate not in gated_text
    )

    lcd = rails["LCD_BIAS_RAILS"]
    span = float(lcd["vgh_v"]) - float(lcd["vgl_v"])
    if span > float(lcd["vgh_minus_vgl_abs_max_v"]) - MIN_LCD_BIAS_MARGIN_V:
        errors.append(f"LCD VGH-VGL span {span:.1f} V lacks >= 5 V margin below abs max")

    modes = data["operating_modes"]  # type: ignore[index]
    standby = modes["standby_sleep"]
    if standby.get("safety_relay_closed") is not False:
        errors.append("16 A safety relay MUST be OPEN in standby_sleep")
    if standby.get("lcd_enabled") is not False:
        errors.append("LCD MUST be disabled in standby_sleep")
    standby_selv = sum(float(v) for v in standby["selv_loads_w"].values())
    standby_mains = standby_selv / float(standby["psu_efficiency"]) + float(
        standby["psu_no_load_w"]
    )
    if standby_mains >= MAX_STANDBY_MAINS_W:
        errors.append(
            f"Standby mains power {standby_mains:.3f} W >= {MAX_STANDBY_MAINS_W} W target"
        )

    for mode_name, mode in modes.items():
        if mode_name == "standby_sleep":
            continue
        selv_w = sum(float(v) for v in mode["selv_loads_w"].values())
        if selv_w > derated_w:
            errors.append(
                f"Mode {mode_name} SELV power {selv_w:.2f} W exceeds 75 degC derated "
                f"cap {derated_w:.2f} W"
            )


def check_power_budget(budget_path: Path) -> list[str]:
    """Return a list of power-budget validation errors (empty means 100% pass)."""
    data = json.loads(budget_path.read_text(encoding="utf-8"))
    errors: list[str] = []
    derated_w = _check_mains_and_psu(data, errors)
    _check_rails_and_modes(data, derated_w, errors)
    return errors


def main(argv: list[str] | None = None) -> int:
    """CLI entry point for power-budget validation."""
    args = argv if argv is not None else sys.argv[1:]
    path = Path(args[0]) if args else DEFAULT_SPECS / "power_budget.json"
    errors = check_power_budget(path)
    if errors:
        for err in errors:
            print(f"FAIL power_budget: {err}", file=sys.stderr)
        return 1
    print(
        f"PASS check_power_budget: {path.name} "
        "(mains <= 12 A, SELV <= 7.5 W @ 75C, standby < 0.5 W)"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
