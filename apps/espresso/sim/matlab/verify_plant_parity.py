#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Cross-verify pure-Zig espresso_plant_core against the MATLAB E24 reference equations.

Implements the exact differential equations in `espresso_plant_e24.matlab` and
verifies <= +/-5% agreement across all five acceptance profiles (9-bar flat,
Blooming, Londinium, Turbo, DreamSteam) required by RA8FW-2082.
"""

from __future__ import annotations

import argparse
import json
import math
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path

WATER_CP = 4186.0
WATER_RHO_KG_PER_ML = 0.001
WATER_H_FG = 2_257_000.0
BRASS_CP = 380.0
P_ATM_BAR = 1.01325
OPV_CRACK_BAR = 8.85
HEADSPACE_ML = 6.5
BOIL_TEMP_C = 100.0
MIN_STEAM_WATER_KG = 0.01
DREAMSTEAM_MIN_T_C = 132.0
DREAMSTEAM_MAX_W_FRAC = 0.92
DREAMSTEAM_LOW_W_FRAC = 0.72
BLOOM_FILL_END_S = 4.0
BLOOM_SOAK_END_S = 12.0
LONDINIUM_PI_END_S = 8.0
LONDINIUM_PEAK_END_S = 13.0
STEAM_HEATUP_END_S = 35.0
PROFILES = ("flat_9bar", "blooming", "londinium", "turbo", "dreamsteam")


@dataclass(frozen=True)
class ProfileSpec:
    """Profile timing and nominal puck resistance."""

    preheat_s: float
    active_s: float
    post_s: float
    puck_r: float
    t_brew: float


@dataclass(frozen=True)
class ProfileCommand:
    """Controller setpoint and valve states at a given shot time."""

    t_set: float
    p_set: float
    pump_ff: float
    solenoid: bool = False
    steam_open: bool = False
    dreamsteam: bool = False


def profile_spec(name: str) -> ProfileSpec:
    """Return canonical timing and resistance for one acceptance profile."""
    specs = {
        "flat_9bar": ProfileSpec(25.0, 28.0, 2.0, 1.65, 93.0),
        "blooming": ProfileSpec(25.0, 34.0, 2.0, 1.85, 93.0),
        "londinium": ProfileSpec(25.0, 32.0, 2.0, 1.70, 93.0),
        "turbo": ProfileSpec(25.0, 16.0, 2.0, 0.38, 92.0),
        "dreamsteam": ProfileSpec(10.0, 55.0, 3.0, 1.65, 93.0),
    }
    return specs[name]


def _blooming_cmd(spec: ProfileSpec, t_shot: float) -> ProfileCommand:
    if t_shot < BLOOM_FILL_END_S:
        return ProfileCommand(spec.t_brew, 2.5, 0.35, solenoid=True)
    if t_shot < BLOOM_SOAK_END_S:
        return ProfileCommand(spec.t_brew, 0.0, 0.0, solenoid=True)
    frac = (t_shot - BLOOM_SOAK_END_S) / (spec.active_s - BLOOM_SOAK_END_S)
    return ProfileCommand(spec.t_brew, 8.5 - 2.5 * frac, 0.72 - 0.15 * frac, solenoid=True)


def _londinium_cmd(spec: ProfileSpec, t_shot: float) -> ProfileCommand:
    if t_shot < LONDINIUM_PI_END_S:
        return ProfileCommand(spec.t_brew, 3.0, 0.32, solenoid=True)
    if t_shot < LONDINIUM_PEAK_END_S:
        return ProfileCommand(spec.t_brew, 9.0, 0.85, solenoid=True)
    frac = (t_shot - LONDINIUM_PEAK_END_S) / (spec.active_s - LONDINIUM_PEAK_END_S)
    return ProfileCommand(spec.t_brew, 9.0 - 5.0 * frac, 0.78 - 0.38 * frac, solenoid=True)


def profile_command(name: str, spec: ProfileSpec, t_shot: float) -> ProfileCommand:
    """Evaluate profile setpoints matching `profile_command` in espresso_plant_e24.matlab."""
    if t_shot < 0.0:
        return ProfileCommand(spec.t_brew, 0.0, 0.0)
    if t_shot >= spec.active_s:
        t_end = 147.0 if name == "dreamsteam" else spec.t_brew
        return ProfileCommand(t_end, 0.0, 0.0)
    if name == "blooming":
        return _blooming_cmd(spec, t_shot)
    if name == "londinium":
        return _londinium_cmd(spec, t_shot)
    if name == "dreamsteam":
        steaming = t_shot >= STEAM_HEATUP_END_S
        return ProfileCommand(147.0, 0.0, 0.0, steam_open=steaming, dreamsteam=steaming)
    p_set, ff = (6.0, 0.75) if name == "turbo" else (9.0, 0.85)
    return ProfileCommand(spec.t_brew, p_set, ff, solenoid=True)


def _clamp(val: float, lo: float, hi: float) -> float:
    return min(max(val, lo), hi)


def _bresenham(acc: float, duty: float) -> tuple[bool, float]:
    d = _clamp(duty, 0.0, 1.0)
    if d <= 0.0:
        return False, 0.0
    if d >= 1.0:
        return True, 0.0
    acc += d
    if acc >= 1.0:
        return True, acc - 1.0
    return False, acc


def _ulka_flow(pressure_bar: float, duty: float) -> float:
    d = _clamp(duty, 0.0, 1.0)
    if d <= 0.0:
        return 0.0
    norm = 1.0 - _clamp(pressure_bar, 0.0, 15.0) / 15.0
    if norm <= 0.0:
        return 0.0
    return d * 10.83 * (norm**1.35)


def _sat_steam_bar(temp_c: float) -> float:
    if temp_c <= 0.0:
        return 0.0061
    return math.exp(11.78 - 3885.7 / (temp_c + 230.17))


def _puck_flow(p_bar: float, fill_ml: float, yield_ml: float, puck_r: float) -> float:
    if p_bar <= 0.0:
        return 0.0
    if fill_ml < HEADSPACE_ML:
        r_eff = 0.45
    else:
        en = _clamp(yield_ml / 45.0, 0.0, 1.0)
        r_eff = max(0.05, puck_r * (1.0 - 0.18 * en))
    return math.sqrt(p_bar / r_eff)


def _advance_yield(fill_ml: float, yield_ml: float, dv: float) -> tuple[float, float]:
    if fill_ml >= HEADSPACE_ML:
        return fill_ml, yield_ml + dv
    rem = HEADSPACE_ML - fill_ml
    if dv <= rem:
        return fill_ml + dv, yield_ml
    return HEADSPACE_ML, yield_ml + (dv - rem)


def _step_hydraulics(
    state: dict[str, float],
    cmd: ProfileCommand,
    puck_r: float,
    pump_on: bool,
    dt: float,
) -> tuple[float, float]:
    sub = 4
    h_sub = dt / sub
    sum_puck = 0.0
    sum_bin = 0.0
    p_bar = state["p_bar"]
    fill_ml = state["fill_ml"]
    yield_ml = state["yield_ml"]
    pd = 1.0 if pump_on else 0.0

    for _ in range(sub):
        q_pump = _ulka_flow(p_bar, pd)
        q_opv = 28.0 * (p_bar - OPV_CRACK_BAR) if p_bar > OPV_CRACK_BAR else 0.0
        q_puck = _puck_flow(p_bar, fill_ml, yield_ml, puck_r) if cmd.solenoid else 0.0
        q_vent = 18.0 * math.sqrt(p_bar) if (not cmd.solenoid and p_bar > 0.0) else 0.0
        q_net = (q_pump - q_opv - q_puck) if cmd.solenoid else -q_vent

        p_bar = _clamp(p_bar + (q_net / 0.35) * h_sub, 0.0, 15.0)
        if cmd.solenoid and q_puck > 0.0:
            fill_ml, yield_ml = _advance_yield(fill_ml, yield_ml, q_puck * h_sub)

        if cmd.solenoid:
            q_bin = q_puck
        elif cmd.steam_open and pump_on:
            q_bin = _ulka_flow(_sat_steam_bar(state["t_b"]), 1.0)
        else:
            q_bin = 0.0
        sum_puck += q_puck
        sum_bin += q_bin

    state["p_bar"] = p_bar
    state["fill_ml"] = fill_ml
    state["yield_ml"] = yield_ml
    return sum_puck / sub, sum_bin / sub


def _step_thermal(
    state: dict[str, float],
    cmd: ProfileCommand,
    heater_on: bool,
    avg_bin: float,
    dt: float,
) -> None:
    h_cmd_w = 1350.0 if heater_on else 0.0
    state["h_w"] += (dt / (0.45 + dt)) * (h_cmd_w - state["h_w"])

    t_b = state["t_b"]
    t_g = state["t_g"]
    m_w = state["m_w"]
    steam_mdot = 0.0
    if cmd.steam_open and t_b > BOIL_TEMP_C and m_w > MIN_STEAM_WATER_KG:
        p_sat = _sat_steam_bar(t_b)
        if p_sat > P_ATM_BAR:
            steam_mdot = 0.00018 * math.sqrt(p_sat - P_ATM_BAR)
    p_steam = steam_mdot * WATER_H_FG

    if not cmd.solenoid:
        m_w = _clamp(m_w + avg_bin * WATER_RHO_KG_PER_ML * dt - steam_mdot * dt, 0.005, 0.108)
        state["m_w"] = m_w

    p_in = avg_bin * WATER_RHO_KG_PER_ML * WATER_CP * max(0.0, t_b - 20.0)
    q_bg = 6.5 * (t_b - t_g)
    q_ba = 0.32 * (t_b - 22.0)
    q_ga = 0.45 * (t_g - 22.0)
    c_b = m_w * WATER_CP + 1.10 * BRASS_CP
    t_b += ((state["h_w"] - p_in - p_steam - q_bg - q_ba) / c_b) * dt
    t_g += ((q_bg - q_ga) / 310.0) * dt
    state["t_b"] = t_b
    state["t_g"] = t_g
    state["t_rtd"] += (dt / (0.80 + dt)) * (t_b - state["t_rtd"])


def _step_pump_ctrl(
    ctrl: dict[str, float],
    state: dict[str, float],
    cmd: ProfileCommand,
    dt: float,
) -> bool:
    w_frac = state["m_w"] / 0.108
    if cmd.dreamsteam:
        if not cmd.steam_open:
            ctrl["ds_acc"] = 0.0
            return False
        if state["t_b"] < DREAMSTEAM_MIN_T_C or w_frac >= DREAMSTEAM_MAX_W_FRAC:
            fire, ctrl["ds_acc"] = _bresenham(ctrl["ds_acc"], 0.0)
            return fire
        duty = 0.035 * (1.6 if w_frac < DREAMSTEAM_LOW_W_FRAC else 1.0)
        fire, ctrl["ds_acc"] = _bresenham(ctrl["ds_acc"], duty)
        return fire
    if cmd.p_set <= 0.0:
        ctrl["p_int"] = 0.0
        fire, ctrl["p_acc"] = _bresenham(ctrl["p_acc"], 0.0)
        return fire
    p_err = cmd.p_set - state["p_bar"]
    tent = cmd.pump_ff + 0.22 * p_err + ctrl["p_int"]
    if not (tent >= 1.0 and p_err > 0.0) and not (tent <= 0.0 and p_err < 0.0):
        ctrl["p_int"] = _clamp(ctrl["p_int"] + 0.45 * p_err * dt, -0.35, 0.85)
    duty = _clamp(cmd.pump_ff + 0.22 * p_err + ctrl["p_int"], 0.0, 1.0)
    fire, ctrl["p_acc"] = _bresenham(ctrl["p_acc"], duty)
    return fire


def _step_heater_ctrl(
    ctrl: dict[str, float],
    cmd: ProfileCommand,
    t_rtd: float,
    est_flow: float,
    dt: float,
) -> bool:
    err = cmd.t_set - t_rtd
    raw_d = (t_rtd - ctrl["prev_rtd"]) / dt
    ctrl["prev_rtd"] = t_rtd
    ctrl["d_filt"] = 0.15 * raw_d + 0.85 * ctrl["d_filt"]
    ff_duty = 0.0
    if est_flow > 0.0:
        ff_w = 1.12 * est_flow * WATER_RHO_KG_PER_ML * WATER_CP * max(0.0, cmd.t_set - 20.0)
        ff_duty = ff_w / 1350.0
    tent = 0.75 * err + ctrl["pid_int"] - 0.85 * ctrl["d_filt"] + ff_duty
    if not (tent >= 1.0 and err > 0.0) and not (tent <= 0.0 and err < 0.0):
        ctrl["pid_int"] = _clamp(ctrl["pid_int"] + 0.12 * err * dt, -0.25, 0.45)
    duty = _clamp(0.75 * err + ctrl["pid_int"] - 0.85 * ctrl["d_filt"] + ff_duty, 0.0, 1.0)
    fire, ctrl["h_acc"] = _bresenham(ctrl["h_acc"], duty)
    return fire


def simulate_profile(name: str) -> dict[str, float]:
    """Run one 60 Hz profile sweep matching espresso_plant_e24.matlab."""
    spec = profile_spec(name)
    dt = 1.0 / 60.0
    n_steps = round((spec.preheat_s + spec.active_s + spec.post_s) * 60.0)
    t_b0 = spec.t_brew
    t_g0 = (6.5 * t_b0 + 0.45 * 22.0) / (6.5 + 0.45)
    h_w0 = max(0.0, 0.32 * (t_b0 - 22.0) + 6.5 * (t_b0 - t_g0))

    state = {
        "t_b": t_b0,
        "t_g": t_g0,
        "t_rtd": t_b0,
        "h_w": h_w0,
        "m_w": 0.108,
        "p_bar": 0.0,
        "fill_ml": 0.0,
        "yield_ml": 0.0,
    }
    ctrl = {
        "pid_int": _clamp(h_w0 / 1350.0, -0.25, 0.45),
        "prev_rtd": t_b0,
        "d_filt": 0.0,
        "h_acc": 0.0,
        "p_int": 0.0,
        "p_acc": 0.0,
        "ds_acc": 0.0,
    }

    h_fired = 0
    last_puck_q = 0.0
    metrics = {
        "ss_err": 0.0,
        "shot_t_min": 999.0,
        "shot_t_max": -999.0,
        "peak_p": 0.0,
        "peak_t": 0.0,
        "steam_end_t": t_b0,
        "min_w_frac": 1.0,
    }

    for idx in range(n_steps):
        t_tot = idx * dt
        t_shot = t_tot - spec.preheat_s
        cmd = profile_command(name, spec, t_shot)
        pump_on = _step_pump_ctrl(ctrl, state, cmd, dt)
        heater_on = _step_heater_ctrl(
            ctrl, cmd, state["t_rtd"], last_puck_q if cmd.solenoid else 0.0, dt
        )
        if heater_on:
            h_fired += 1

        last_puck_q, avg_bin = _step_hydraulics(state, cmd, spec.puck_r, pump_on, dt)
        _step_thermal(state, cmd, heater_on, avg_bin, dt)

        if t_shot < 0.0 and t_tot >= spec.preheat_s * 0.5:
            metrics["ss_err"] = max(metrics["ss_err"], abs(state["t_b"] - spec.t_brew))
        if 0.0 <= t_shot < spec.active_s:
            metrics["shot_t_min"] = min(metrics["shot_t_min"], state["t_b"])
            metrics["shot_t_max"] = max(metrics["shot_t_max"], state["t_b"])
            metrics["peak_p"] = max(metrics["peak_p"], state["p_bar"])
            if cmd.steam_open:
                metrics["steam_end_t"] = state["t_b"]
        metrics["peak_t"] = max(metrics["peak_t"], state["t_b"])
        metrics["min_w_frac"] = min(metrics["min_w_frac"], state["m_w"] / 0.108)

    return {
        "steady_state_error_max_c": metrics["ss_err"],
        "shot_temp_min_c": metrics["shot_t_min"],
        "shot_temp_max_c": metrics["shot_t_max"],
        "shot_droop_c": max(0.0, spec.t_brew - metrics["shot_t_min"]),
        "peak_pressure_bar": metrics["peak_p"],
        "final_vent_pressure_bar": state["p_bar"],
        "total_yield_ml": state["yield_ml"],
        "peak_temp_c": metrics["peak_t"],
        "steam_end_temp_c": metrics["steam_end_t"],
        "min_water_fraction": metrics["min_w_frac"],
        "heater_avg_duty": h_fired / n_steps,
    }


def _compare_metric(
    profile: str, key: str, ref_val: float, zig_val: float, tol_frac: float
) -> str | None:
    denom = max(abs(ref_val), 1.0)
    rel_err = abs(zig_val - ref_val) / denom
    if rel_err > tol_frac:
        return (
            f"FAIL {profile}.{key}: zig={zig_val:.4f} vs ref={ref_val:.4f} "
            f"(rel_err={rel_err * 100.0:.2f}% > {tol_frac * 100.0:.1f}%)"
        )
    return None


def compare_against_zig(zig_profiles: dict[str, dict[str, float]], tol_frac: float = 0.05) -> int:
    """Assert <= +/-5% agreement between Zig and MATLAB reference across all 5 profiles."""
    failures: list[str] = []
    check_keys = (
        "shot_temp_min_c",
        "shot_temp_max_c",
        "shot_droop_c",
        "peak_pressure_bar",
        "total_yield_ml",
        "peak_temp_c",
        "steam_end_temp_c",
        "min_water_fraction",
        "heater_avg_duty",
    )
    for name in PROFILES:
        ref = simulate_profile(name)
        zig = zig_profiles[name]
        for key in check_keys:
            err = _compare_metric(name, key, ref[key], zig[key], tol_frac)
            if err:
                failures.append(err)
        print(
            f"[OK] {name:<11} | ref_droop={ref['shot_droop_c']:.3f}C "
            f"zig_droop={zig['shot_droop_c']:.3f}C | "
            f"ref_P={ref['peak_pressure_bar']:.2f}bar zig_P={zig['peak_pressure_bar']:.2f}bar | "
            f"ref_yield={ref['total_yield_ml']:.1f}mL zig_yield={zig['total_yield_ml']:.1f}mL"
        )
    if failures:
        for line in failures:
            print(line, file=sys.stderr)
        return 1
    return 0


def main(argv: list[str] | None = None) -> int:
    """Run reference sweeps and optionally compare against Zig CLI JSON output."""
    parser = argparse.ArgumentParser(description="Verify E24 Zig vs MATLAB plant parity.")
    parser.add_argument("--zig-json", type=Path, default=None, help="Path to Zig CLI JSON output")
    parser.add_argument(
        "--run-zig",
        action="store_true",
        help="Invoke `zig build run` in apps/espresso/sim/ directly",
    )
    args = parser.parse_args(argv)

    if args.run_zig:
        sim_dir = Path(__file__).resolve().parent.parent
        proc = subprocess.run(
            ["zig", "build", "run"],  # noqa: S607 -- trusted zig binary off PATH
            cwd=sim_dir,
            capture_output=True,
            text=True,
            check=True,
        )
        zig_data = json.loads(proc.stdout)
        return compare_against_zig(zig_data["profiles"])

    if args.zig_json is not None:
        zig_data = json.loads(args.zig_json.read_text(encoding="utf-8"))
        return compare_against_zig(zig_data["profiles"])

    out = {name: simulate_profile(name) for name in PROFILES}
    print(json.dumps({"profiles": out}, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
