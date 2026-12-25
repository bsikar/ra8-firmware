#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Verify HIL lane SW4 DIP switch state and write structured run summaries."""

from __future__ import annotations

import argparse
import json
import os
import re
import shlex
import subprocess
import sys
import tempfile
from dataclasses import dataclass
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from hil_lane_schema import (
    EXIT_CONFIG_ERROR,
    EXIT_FAIL,
    EXIT_PASS,
    EXIT_SKIP_PROBE,
    EXIT_USAGE_ERROR,
    VALID_SWITCH_KEYS,
    VALID_SWITCH_VALUES,
    LaneSchemaError,
    default_lanes_config,
    default_repo_root,
    discover_lane_apps,
    fail_schema,
    format_switches,
    get_board_cfg,
    load_lanes_config,
    parse_pins_env_sw4,
    resolve_lane,
    resolve_profile_name,
    validate_lanes_config,
)

__all__ = [
    "EXIT_CONFIG_ERROR",
    "EXIT_FAIL",
    "EXIT_PASS",
    "EXIT_SKIP_PROBE",
    "EXIT_USAGE_ERROR",
    "LaneSchemaError",
    "RunSummarySpec",
    "Sw4Observation",
    "Sw4VerifyOptions",
    "default_lanes_config",
    "default_repo_root",
    "discover_lane_apps",
    "format_switches",
    "load_lanes_config",
    "parse_pins_env_sw4",
    "parse_sw4_spec",
    "read_rig_sw4_file",
    "resolve_lane",
    "resolve_profile_name",
    "validate_lanes_config",
    "verify_sw4",
    "write_run_summary",
]

DEFAULT_RIG_SW4_FILES = (
    Path("/etc/ra8-ci/sw4-profile.json"),
    Path("/etc/ra8-ci/sw4-profile.env"),
)
PROBE_TIMEOUT_S = 15
CASE_REASON_COL = 2
SWITCH_ASSIGN_RE = re.compile(
    r"^(?:RA8_)?SW4[-_]?([1-8])=(ON|OFF)$|^([1-8])=(ON|OFF)$",
    re.IGNORECASE,
)


@dataclass(frozen=True)
class Sw4Target:
    """Resolved lane target requiring an SW4 DIP switch profile."""

    board: str
    lane: str
    required_profile: str
    required_switches: dict[str, str]
    defining: list[str]


@dataclass(frozen=True)
class Sw4Observation:
    """Observed hardware SW4 state returned by a probe, env, or rig file."""

    source: str
    ok: bool
    profile: str | None
    switches: dict[str, str] | None
    error: str


@dataclass(frozen=True)
class Sw4Outcome:
    """Outcome fields for a completed SW4 verification check."""

    verdict: str
    exit_code: int
    board: str
    lane: str
    observation: Sw4Observation | None
    confirmed: tuple[bool, str | None]
    source: str
    reason: str


@dataclass(frozen=True)
class Sw4VerifyOptions:
    """Optional inputs controlling SW4 verification for a HIL run."""

    app_dir: str | None = None
    case_ids: list[str] | None = None
    sw4_confirmed: str | None = None
    sw4_actual: str | None = None
    sw4_probe_cmd: str | None = None
    rig_sw4_file: Path | None = None
    deployment_file: Path | None = None
    env: dict[str, str] | None = None


@dataclass(frozen=True)
class RunSummarySpec:
    """Structured inputs for writing a HIL run summary JSON file."""

    verdict: str
    exit_code: int
    board: str
    lane: str
    sw4: dict[str, object] | None
    coprocessor_probe: dict[str, object] | None
    cases: list[dict[str, object]]
    skip_reason: str | None = None


def _match_switches_to_profile(
    switches: dict[str, str],
    board_cfg: dict[str, object],
) -> str | None:
    """Return the canonical profile matching switches on lane-defining positions, if unique."""
    profiles = board_cfg.get("sw4_profiles")
    if not isinstance(profiles, dict):
        return None
    matches: list[str] = []
    for canonical, prof in profiles.items():
        if not isinstance(prof, dict):
            continue
        prof_sw = prof.get("switches", {})
        defining = prof.get("lane_defining_switches", [])
        if not isinstance(prof_sw, dict) or not isinstance(defining, list):
            continue
        if all(switches.get(k) == prof_sw.get(k) for k in defining):
            matches.append(str(canonical))
    return matches[0] if len(matches) == 1 else None


def _parse_switch_kv_tokens(text: str) -> dict[str, str] | None:
    """Parse SW4-1=OFF,SW4-2=OFF,... or RA8_SW4_1=OFF lines into a switch map."""
    tokens = [tok for tok in re.split(r"[\s,;]+", text.strip()) if tok]
    if not tokens:
        return None
    parsed: dict[str, str] = {}
    for tok in tokens:
        match = SWITCH_ASSIGN_RE.match(tok)
        if not match:
            return None
        key = match.group(1) or match.group(3)
        val = (match.group(2) or match.group(4)).upper()
        parsed[key] = val
    return parsed or None


def _normalize_switch_map(raw_sw: dict[object, object]) -> dict[str, str] | None:
    """Normalize a raw JSON switch mapping or return None on invalid/conflicting entries."""
    norm: dict[str, str] = {}
    for k, v in raw_sw.items():
        if not isinstance(k, str) or not isinstance(v, str):
            return None
        key_s = re.sub(r"^(?:RA8_)?SW4[-_]?", "", k.strip(), flags=re.IGNORECASE)
        val_s = v.strip().upper()
        if key_s not in VALID_SWITCH_KEYS or val_s not in VALID_SWITCH_VALUES:
            return None
        if key_s in norm and norm[key_s] != val_s:
            return None
        norm[key_s] = val_s
    return norm


def _extract_sw4_from_dict(
    obj: dict[str, object],
    board_cfg: dict[str, object],
) -> tuple[str | None, dict[str, str] | None]:
    """Extract (profile, switches) from a JSON object emitted by a probe or rig file."""
    raw_prof = obj.get("profile") if "profile" in obj else obj.get("sw4_profile")
    raw_sw = obj.get("switches") if "switches" in obj else obj.get("sw4_switches")
    if (raw_prof is not None and not isinstance(raw_prof, str)) or (
        raw_sw is not None and not isinstance(raw_sw, dict)
    ):
        return (None, None)
    switches: dict[str, str] | None = None
    if isinstance(raw_sw, dict) and raw_sw:
        switches = _normalize_switch_map(raw_sw)
        if switches is None:
            return (None, None)

    profile: str | None = None
    if isinstance(raw_prof, str) and raw_prof.strip():
        profile = resolve_profile_name(board_cfg, raw_prof)
        if profile is None:
            return (None, None)
        if switches is None:
            profiles = board_cfg["sw4_profiles"]
            if isinstance(profiles, dict) and isinstance(profiles.get(profile), dict):
                switches = dict(profiles[profile]["switches"])
    elif switches is not None:
        profile = _match_switches_to_profile(switches, board_cfg)

    return (profile, switches)


def parse_sw4_spec(
    raw: str,
    board_cfg: dict[str, object],
) -> tuple[str | None, dict[str, str] | None]:
    """Parse a profile name, switch string, or JSON payload into (profile, switches)."""
    text = raw.strip()
    result: tuple[str | None, dict[str, str] | None] = (None, None)
    if text.startswith("{"):
        try:
            obj = json.loads(text)
        except json.JSONDecodeError:
            obj = None
        if isinstance(obj, dict):
            result = _extract_sw4_from_dict(obj, board_cfg)
    elif text:
        profile = resolve_profile_name(board_cfg, text)
        if profile is not None:
            profiles = board_cfg["sw4_profiles"]
            if isinstance(profiles, dict) and isinstance(profiles.get(profile), dict):
                result = (profile, dict(profiles[profile]["switches"]))
        else:
            kv_switches = _parse_switch_kv_tokens(text)
            if kv_switches is not None:
                result = (_match_switches_to_profile(kv_switches, board_cfg), kv_switches)
    return result


def _read_deployment_sw4(path: Path, board: str, board_cfg: dict[str, object]) -> str | None:
    """Scan a deployment.yml file for a board-scoped sw4_profile entry without PyYAML."""
    if not path.is_file():
        return None
    in_board = False
    board_indent = -1
    for raw in path.read_text(encoding="utf-8", errors="replace").splitlines():
        if not raw.strip() or raw.lstrip().startswith("#"):
            continue
        indent = len(raw) - len(raw.lstrip(" "))
        stripped = raw.strip()
        if stripped == f"{board}:":
            in_board = True
            board_indent = indent
            continue
        if in_board:
            if indent <= board_indent:
                in_board = False
                continue
            if stripped.startswith("sw4_profile:"):
                raw_val = stripped.split(":", 1)[1].strip()
                if raw_val and raw_val[0] not in ('"', "'"):
                    raw_val = raw_val.split("#", 1)[0].strip()
                val = raw_val.strip("\"'")
                return resolve_profile_name(board_cfg, val) or val
    return None


def _parse_rig_sw4_json(
    text: str,
    path: Path,
    board: str,
    board_cfg: dict[str, object],
) -> Sw4Observation:
    """Parse JSON rig SW4 state file into a Sw4Observation."""
    try:
        obj = json.loads(text)
    except json.JSONDecodeError as exc:
        return Sw4Observation(
            source="rig_config",
            ok=False,
            profile=None,
            switches=None,
            error=f"invalid JSON in {path}: {exc}",
        )
    if not isinstance(obj, dict):
        return Sw4Observation(
            source="rig_config",
            ok=False,
            profile=None,
            switches=None,
            error=f"{path} must be a JSON object",
        )
    boards = obj.get("boards")
    scoped = boards.get(board) if isinstance(boards, dict) else None
    target = scoped if isinstance(scoped, dict) else obj
    prof, sw = _extract_sw4_from_dict(target, board_cfg)
    if prof is None and sw is None:
        return Sw4Observation(
            source="rig_config",
            ok=False,
            profile=None,
            switches=None,
            error=f"unrecognized SW4 in {path}",
        )
    return Sw4Observation(source="rig_config", ok=True, profile=prof, switches=sw, error="")


def _parse_rig_sw4_env(text: str, path: Path, board_cfg: dict[str, object]) -> Sw4Observation:
    """Parse KEY=VALUE rig SW4 state file into a Sw4Observation."""
    sw_map: dict[str, str] = {}
    prof_val: str | None = None
    for raw_line in text.splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, val = (p.strip() for p in line.split("=", 1))
        val = val.strip("\"'")
        if key in ("RA8_HIL_SW4_PROFILE", "SW4_PROFILE"):
            prof_val = val
        elif SWITCH_ASSIGN_RE.match(f"{key}={val}"):
            parsed = _parse_switch_kv_tokens(f"{key}={val}")
            if parsed:
                sw_map.update(parsed)

    if prof_val is not None:
        resolved = resolve_profile_name(board_cfg, prof_val)
        if resolved is None:
            return Sw4Observation(
                source="rig_config",
                ok=False,
                profile=None,
                switches=None,
                error=f"unknown SW4 profile '{prof_val}' in {path}",
            )
        if not sw_map:
            profiles = board_cfg["sw4_profiles"]
            if isinstance(profiles, dict) and isinstance(profiles.get(resolved), dict):
                sw_map = dict(profiles[resolved]["switches"])
        return Sw4Observation(
            source="rig_config", ok=True, profile=resolved, switches=sw_map or None, error=""
        )
    if sw_map:
        return Sw4Observation(
            source="rig_config",
            ok=True,
            profile=_match_switches_to_profile(sw_map, board_cfg),
            switches=sw_map,
            error="",
        )
    return Sw4Observation(
        source="rig_config",
        ok=False,
        profile=None,
        switches=None,
        error=f"no SW4 fields found in {path}",
    )


def read_rig_sw4_file(path: Path, board: str, board_cfg: dict[str, object]) -> Sw4Observation:
    """Read SW4 state from a JSON or KEY=VALUE rig config file."""
    try:
        text = path.read_text(encoding="utf-8", errors="replace").strip()
    except OSError as exc:
        return Sw4Observation(
            source="rig_config",
            ok=False,
            profile=None,
            switches=None,
            error=f"failed to read {path}: {exc}",
        )
    if not text:
        return Sw4Observation(
            source="rig_config",
            ok=False,
            profile=None,
            switches=None,
            error=f"rig SW4 file is empty: {path}",
        )
    if text.startswith("{"):
        return _parse_rig_sw4_json(text, path, board, board_cfg)
    return _parse_rig_sw4_env(text, path, board_cfg)


def _run_sw4_probe(
    probe_cmd: str,
    board: str,
    lane: str,
    board_cfg: dict[str, object],
) -> Sw4Observation:
    """Execute an automated SW4 probe command and parse its stdout reading."""
    try:
        cmd_parts = shlex.split(probe_cmd)
    except ValueError as exc:
        return Sw4Observation(
            source="automated_probe",
            ok=False,
            profile=None,
            switches=None,
            error=f"invalid SW4 probe command syntax: {exc}",
        )
    if not cmd_parts:
        return Sw4Observation(
            source="automated_probe",
            ok=False,
            profile=None,
            switches=None,
            error="empty SW4 probe command",
        )
    argv = [*cmd_parts, "--board", board, "--lane", lane]
    try:
        proc = subprocess.run(  # noqa: S603 -- operator-configured SW4 probe executable
            argv,
            capture_output=True,
            text=True,
            timeout=PROBE_TIMEOUT_S,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired) as exc:
        return Sw4Observation(
            source="automated_probe",
            ok=False,
            profile=None,
            switches=None,
            error=f"SW4 probe failed to run: {exc}",
        )
    if proc.returncode != 0:
        detail = (proc.stderr or proc.stdout).strip()
        msg = f"SW4 probe exited {proc.returncode}" + (f": {detail}" if detail else "")
        return Sw4Observation(
            source="automated_probe", ok=False, profile=None, switches=None, error=msg
        )
    prof, sw = parse_sw4_spec(proc.stdout.strip(), board_cfg)
    if prof is None and sw is None:
        return Sw4Observation(
            source="automated_probe",
            ok=False,
            profile=None,
            switches=None,
            error=f"SW4 probe returned unparseable state: {proc.stdout.strip()!r}",
        )
    return Sw4Observation(source="automated_probe", ok=True, profile=prof, switches=sw, error="")


def _switches_match_required(
    observed_switches: dict[str, str],
    required_switches: dict[str, str],
    defining: list[str],
) -> list[str]:
    """Return mismatch descriptions between observed and required SW4 switches."""
    mismatches: list[str] = []
    for key in defining:
        obs_val = observed_switches.get(key)
        req_val = required_switches[key]
        if obs_val != req_val:
            mismatches.append(f"SW4-{key}: observed={obs_val or 'MISSING'}, required={req_val}")
    for key, obs_val in sorted(observed_switches.items()):
        if key not in defining and key in required_switches and obs_val != required_switches[key]:
            mismatches.append(f"SW4-{key}: observed={obs_val}, required={required_switches[key]}")
    return mismatches


def _resolve_rig_file_path(opts: Sw4VerifyOptions, env: dict[str, str]) -> Path | None:
    """Return the first configured or existing rig SW4 file path, if any."""
    if opts.rig_sw4_file is not None:
        return opts.rig_sw4_file
    env_rig = env.get("RA8_HIL_RIG_SW4_FILE", "").strip()
    if env_rig:
        return Path(env_rig)
    for candidate in DEFAULT_RIG_SW4_FILES:
        if candidate.is_file():
            return candidate
    return None


def _resolve_observed_sw4(
    board: str,
    lane: str,
    board_cfg: dict[str, object],
    opts: Sw4VerifyOptions,
    env: dict[str, str],
) -> Sw4Observation | None:
    """Resolve observed hardware SW4 state from probe, flag/env, rig file, or deployment."""
    probe = opts.sw4_probe_cmd or env.get("RA8_HIL_SW4_PROBE_CMD", "").strip()
    if probe:
        return _run_sw4_probe(probe, board, lane, board_cfg)

    actual = (
        opts.sw4_actual
        or env.get("RA8_HIL_SW4_STATE", "").strip()
        or env.get("RA8_HIL_SW4_PROFILE", "").strip()
    )
    if actual:
        prof, sw = parse_sw4_spec(actual, board_cfg)
        ok = prof is not None or sw is not None
        err = "" if ok else f"unrecognized SW4 value: {actual!r}"
        return Sw4Observation(source="rig_env", ok=ok, profile=prof, switches=sw, error=err)

    rig_path = _resolve_rig_file_path(opts, env)
    if rig_path is not None:
        return read_rig_sw4_file(rig_path, board, board_cfg)

    if opts.deployment_file and opts.deployment_file.is_file():
        dep_val = _read_deployment_sw4(opts.deployment_file, board, board_cfg)
        if dep_val is not None:
            prof, sw = parse_sw4_spec(dep_val, board_cfg)
            ok = prof is not None or sw is not None
            err = "" if ok else f"unrecognized deployment sw4_profile '{dep_val}' for {board}"
            return Sw4Observation(
                source="deployment_config", ok=ok, profile=prof, switches=sw, error=err
            )

    return None


def _sw4_result_dict(
    target: Sw4Target | None,
    outcome: Sw4Outcome,
) -> dict[str, object]:
    """Construct a normalized SW4 verification result dictionary."""
    op_confirmed, op_profile = outcome.confirmed
    obs = outcome.observation
    return {
        "verdict": outcome.verdict,
        "exit_code": outcome.exit_code,
        "board": outcome.board,
        "lane": outcome.lane,
        "required_profile": target.required_profile if target else None,
        "required_switches": target.required_switches if target else None,
        "required_summary": (
            format_switches(target.required_switches, target.defining) if target else None
        ),
        "observed_profile": obs.profile if obs else None,
        "observed_switches": obs.switches if obs else None,
        "operator_confirmed": op_confirmed,
        "operator_confirmed_profile": op_profile,
        "verification_source": outcome.source,
        "reason": outcome.reason,
    }


def _check_operator_confirmation(
    raw_confirmed: str,
    target: Sw4Target,
    board_cfg: dict[str, object],
) -> tuple[str | None, dict[str, object] | None]:
    """Validate --sw4-confirmed value; return (canonical_profile, error_result_or_none)."""
    if not raw_confirmed:
        return (None, None)
    req_fmt = format_switches(target.required_switches, target.defining)
    confirmed_profile = resolve_profile_name(board_cfg, raw_confirmed)
    if confirmed_profile is None:
        outcome = Sw4Outcome(
            verdict="CONFIG_ERROR",
            exit_code=EXIT_CONFIG_ERROR,
            board=target.board,
            lane=target.lane,
            observation=None,
            confirmed=(False, raw_confirmed),
            source="operator_confirmed",
            reason=(
                f"unknown --sw4-confirmed profile '{raw_confirmed}' for {target.board}; "
                f"lane '{target.lane}' requires '{target.required_profile}' ({req_fmt})"
            ),
        )
        return (None, _sw4_result_dict(target, outcome))
    if confirmed_profile != target.required_profile:
        obs = Sw4Observation(
            source="operator_confirmed",
            ok=True,
            profile=confirmed_profile,
            switches=None,
            error="",
        )
        outcome = Sw4Outcome(
            verdict="CONFIG_ERROR",
            exit_code=EXIT_CONFIG_ERROR,
            board=target.board,
            lane=target.lane,
            observation=obs,
            confirmed=(True, confirmed_profile),
            source="operator_confirmed",
            reason=(
                f"SW4 mismatch: operator confirmed '{confirmed_profile}' but lane "
                f"'{target.lane}' requires '{target.required_profile}' ({req_fmt})"
            ),
        )
        return (None, _sw4_result_dict(target, outcome))
    return (confirmed_profile, None)


def _evaluate_observed_sw4(
    obs: Sw4Observation,
    target: Sw4Target,
    confirmed_profile: str | None,
) -> dict[str, object]:
    """Compare observed hardware SW4 reading against required lane switches."""
    req_fmt = format_switches(target.required_switches, target.defining)
    confirmed = (confirmed_profile is not None, confirmed_profile)
    if not obs.ok or obs.switches is None:
        return _sw4_result_dict(
            target,
            Sw4Outcome(
                verdict="CONFIG_ERROR",
                exit_code=EXIT_CONFIG_ERROR,
                board=target.board,
                lane=target.lane,
                observation=obs,
                confirmed=confirmed,
                source=obs.source,
                reason=f"SW4 verification failed via {obs.source}: {obs.error}",
            ),
        )
    mismatches = _switches_match_required(obs.switches, target.required_switches, target.defining)
    if mismatches or (obs.profile is not None and obs.profile != target.required_profile):
        detail = "; ".join(mismatches) if mismatches else f"observed profile '{obs.profile}'"
        return _sw4_result_dict(
            target,
            Sw4Outcome(
                verdict="CONFIG_ERROR",
                exit_code=EXIT_CONFIG_ERROR,
                board=target.board,
                lane=target.lane,
                observation=obs,
                confirmed=confirmed,
                source=obs.source,
                reason=(
                    f"SW4 mismatch via {obs.source}: {detail}; lane '{target.lane}' requires "
                    f"'{target.required_profile}' ({req_fmt})"
                ),
            ),
        )
    source_label = f"{obs.source}+operator_confirmed" if confirmed_profile else obs.source
    verified_obs = Sw4Observation(
        source=source_label,
        ok=True,
        profile=obs.profile or target.required_profile,
        switches=obs.switches,
        error="",
    )
    return _sw4_result_dict(
        target,
        Sw4Outcome(
            verdict="PASS",
            exit_code=EXIT_PASS,
            board=target.board,
            lane=target.lane,
            observation=verified_obs,
            confirmed=confirmed,
            source=source_label,
            reason=(
                f"SW4 verified for {target.board} lane '{target.lane}' "
                f"({target.required_profile}: {req_fmt}) via {source_label}"
            ),
        ),
    )


def verify_sw4(
    lanes_cfg: dict[str, object],
    board: str,
    lane_name: str | None = None,
    options: Sw4VerifyOptions | None = None,
) -> dict[str, object]:
    """Verify board SW4 DIP switch state against the lane's declared hardware requirement."""
    opts = options or Sw4VerifyOptions()
    eff_env = dict(os.environ) if opts.env is None else dict(opts.env)
    lane_info = resolve_lane(
        lanes_cfg,
        board,
        lane_name=lane_name,
        app_dir=opts.app_dir,
        case_ids=opts.case_ids,
    )
    lane = str(lane_info["lane"])
    req_profile = lane_info["required_sw4_profile"]
    req_switches = lane_info["required_sw4_switches"]
    defining = list(lane_info["lane_defining_switches"])
    board_cfg = get_board_cfg(lanes_cfg, board)

    if not isinstance(req_profile, str) or not isinstance(req_switches, dict):
        return _sw4_result_dict(
            None,
            Sw4Outcome(
                verdict="PASS",
                exit_code=EXIT_PASS,
                board=board,
                lane=lane,
                observation=None,
                confirmed=(False, None),
                source="not_applicable",
                reason=f"board '{board}' lane '{lane}' has no SW4 DIP switch requirement",
            ),
        )

    target = Sw4Target(board, lane, req_profile, req_switches, defining)
    raw_confirmed = (opts.sw4_confirmed or eff_env.get("RA8_HIL_SW4_CONFIRMED", "")).strip()
    confirmed_profile, confirm_err = _check_operator_confirmation(raw_confirmed, target, board_cfg)
    if confirm_err is not None:
        return confirm_err

    obs = _resolve_observed_sw4(board, lane, board_cfg, opts, eff_env)
    if obs is not None:
        return _evaluate_observed_sw4(obs, target, confirmed_profile)

    req_fmt = format_switches(req_switches, defining)
    if confirmed_profile is not None:
        op_obs = Sw4Observation(
            source="operator_confirmed",
            ok=True,
            profile=confirmed_profile,
            switches=dict(req_switches),
            error="",
        )
        return _sw4_result_dict(
            target,
            Sw4Outcome(
                verdict="PASS",
                exit_code=EXIT_PASS,
                board=board,
                lane=lane,
                observation=op_obs,
                confirmed=(True, confirmed_profile),
                source="operator_confirmed",
                reason=(
                    f"SW4 confirmed by operator for {board} lane '{lane}' "
                    f"({req_profile}: {req_fmt})"
                ),
            ),
        )

    return _sw4_result_dict(
        target,
        Sw4Outcome(
            verdict="CONFIG_ERROR",
            exit_code=EXIT_CONFIG_ERROR,
            board=board,
            lane=lane,
            observation=None,
            confirmed=(False, None),
            source="unverified",
            reason=(
                f"SW4 state unverified for {board} lane '{lane}'; required profile '{req_profile}' "
                f"({req_fmt}). Pass --sw4-confirmed {req_profile}, set RA8_HIL_SW4_PROFILE, "
                "configure a rig SW4 file, or provide --sw4-probe-cmd."
            ),
        ),
    )


def write_run_summary(summary_path: Path, spec: RunSummarySpec) -> dict[str, object]:
    """Atomically write a structured HIL run summary JSON file."""
    passed = sum(1 for c in spec.cases if c.get("verdict") == "PASS")
    failed = sum(1 for c in spec.cases if c.get("verdict") == "FAIL")
    skipped = sum(1 for c in spec.cases if c.get("verdict") == "SKIP")
    payload: dict[str, object] = {
        "schema_version": 1,
        "verdict": spec.verdict,
        "exit_code": spec.exit_code,
        "board": spec.board,
        "lane": spec.lane,
        "sw4": spec.sw4,
        "coprocessor_probe": spec.coprocessor_probe,
        "counts": {
            "total": len(spec.cases),
            "passed": passed,
            "failed": failed,
            "skipped": skipped,
        },
        "cases": spec.cases,
    }
    if spec.skip_reason:
        payload["skip_reason"] = spec.skip_reason

    summary_path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix=".hil-summary.", dir=str(summary_path.parent))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(json.dumps(payload, indent=2) + "\n")
        Path(tmp_name).replace(summary_path)
    except OSError:
        Path(tmp_name).unlink(missing_ok=True)
        raise
    return payload


def _cmd_validate(args: argparse.Namespace) -> int:
    """Handle the 'validate' CLI subcommand."""
    cfg = validate_lanes_config(args.config, args.repo_root, check_pins_env=not args.no_pins_check)
    boards = cfg["boards"]
    if not isinstance(boards, dict):
        fail_schema("'boards' must be an object")
    summary = {
        b: sorted(bcfg["lanes"].keys())
        for b, bcfg in boards.items()
        if isinstance(bcfg, dict) and isinstance(bcfg.get("lanes"), dict)
    }
    print(f"hil-lanes valid: {summary}")
    return EXIT_PASS


def _cmd_resolve_lane(args: argparse.Namespace) -> int:
    """Handle the 'resolve-lane' CLI subcommand."""
    cfg = validate_lanes_config(args.config, args.repo_root, check_pins_env=False)
    case_ids: list[str] = list(args.case_id or [])
    if args.manifest:
        manifest_path = Path(args.manifest)
        try:
            m_data = json.loads(manifest_path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError) as exc:
            fail_schema(f"cannot read manifest {manifest_path}: {exc}")
        if not isinstance(m_data, dict):
            fail_schema(f"manifest {manifest_path} must be a JSON object")
        if not args.lane and isinstance(m_data.get("lane"), str):
            args.lane = m_data["lane"]
        case_ids.extend(
            entry["id"]
            for entry in m_data.get("cases", [])
            if isinstance(entry, dict) and isinstance(entry.get("id"), str)
        )
    resolved = resolve_lane(
        cfg,
        args.board,
        lane_name=args.lane,
        app_dir=args.app_dir,
        case_ids=case_ids or None,
    )
    print(json.dumps(resolved, indent=2))
    return EXIT_PASS


def _cmd_discover_apps(args: argparse.Namespace) -> int:
    """Handle the 'discover-apps' CLI subcommand."""
    cfg = validate_lanes_config(args.config, args.repo_root, check_pins_env=False)
    apps = discover_lane_apps(cfg, args.board, args.lane, args.repo_root)
    if args.json:
        print(json.dumps(apps, indent=2))
    else:
        for app in apps:
            print(app)
    return EXIT_PASS


def _cmd_check_sw4(args: argparse.Namespace) -> int:
    """Handle the 'check-sw4' CLI subcommand."""
    cfg = validate_lanes_config(args.config, args.repo_root, check_pins_env=False)
    opts = Sw4VerifyOptions(
        app_dir=args.app_dir,
        case_ids=list(args.case_id or []) or None,
        sw4_confirmed=args.sw4_confirmed,
        sw4_actual=args.sw4_actual,
        sw4_probe_cmd=args.sw4_probe_cmd,
        rig_sw4_file=Path(args.rig_sw4_file) if args.rig_sw4_file else None,
        deployment_file=Path(args.deployment_file) if args.deployment_file else None,
    )
    result = verify_sw4(cfg, args.board, lane_name=args.lane, options=opts)
    print(json.dumps(result))
    if result["verdict"] != "PASS":
        print(f"CONFIG_ERROR: {result['reason']}", file=sys.stderr)
    return int(result["exit_code"])


def _parse_optional_json_object(raw: str, flag_name: str) -> dict[str, object] | None:
    """Parse an optional CLI JSON object flag or raise LaneSchemaError."""
    if not raw:
        return None
    try:
        parsed = json.loads(raw)
    except json.JSONDecodeError as exc:
        fail_schema(f"invalid JSON for {flag_name}: {exc}")
    if parsed is not None and not isinstance(parsed, dict):
        fail_schema(f"{flag_name} must be a JSON object or null")
    return parsed


def _cmd_write_summary(args: argparse.Namespace) -> int:
    """Handle the 'write-summary' CLI subcommand."""
    sw4_obj = _parse_optional_json_object(args.sw4_json, "--sw4-json")
    coproc_obj = _parse_optional_json_object(args.coprocessor_json, "--coprocessor-json")
    cases: list[dict[str, object]] = []
    if args.cases_file and Path(args.cases_file).is_file():
        for idx, raw_line in enumerate(
            Path(args.cases_file).read_text(encoding="utf-8").splitlines(), start=1
        ):
            line = raw_line.strip()
            if not line:
                continue
            parts = line.split("\t")
            if len(parts) < CASE_REASON_COL:
                fail_schema(f"malformed cases row {idx} in {args.cases_file}: expected TSV")
            entry: dict[str, object] = {"id": parts[0], "verdict": parts[1]}
            if len(parts) > CASE_REASON_COL and parts[CASE_REASON_COL]:
                entry["reason"] = parts[CASE_REASON_COL]
            cases.append(entry)
    spec = RunSummarySpec(
        verdict=args.verdict,
        exit_code=args.exit_code,
        board=args.board,
        lane=args.lane,
        sw4=sw4_obj,
        coprocessor_probe=coproc_obj,
        cases=cases,
        skip_reason=args.skip_reason or None,
    )
    write_run_summary(Path(args.output), spec)
    return EXIT_PASS


def _build_parser() -> argparse.ArgumentParser:
    """Construct the CLI argument parser."""
    repo_root = default_repo_root()
    parser = argparse.ArgumentParser(description="HIL lane SW4 verification and discovery tool")
    parser.add_argument("--config", type=Path, default=default_lanes_config(repo_root))
    parser.add_argument("--repo-root", type=Path, default=repo_root)
    sub = parser.add_subparsers(dest="command", required=True)

    val_p = sub.add_parser("validate", help="Validate ci/hil-lanes.json and pins.env parity")
    val_p.add_argument("--no-pins-check", action="store_true")

    res_p = sub.add_parser("resolve-lane", help="Resolve canonical lane metadata for a board")
    res_p.add_argument("--board", required=True)
    res_p.add_argument("--lane", default=None)
    res_p.add_argument("--app-dir", default=None)
    res_p.add_argument("--manifest", default=None)
    res_p.add_argument("--case-id", action="append", default=[])

    disc_p = sub.add_parser("discover-apps", help="Dynamically discover apps for a board lane")
    disc_p.add_argument("--board", required=True)
    disc_p.add_argument("--lane", required=True)
    disc_p.add_argument("--json", action="store_true")

    chk_p = sub.add_parser("check-sw4", help="Verify SW4 DIP configuration before flashing")
    chk_p.add_argument("--board", required=True)
    chk_p.add_argument("--lane", default=None)
    chk_p.add_argument("--app-dir", default=None)
    chk_p.add_argument("--case-id", action="append", default=[])
    chk_p.add_argument("--sw4-confirmed", default=None)
    chk_p.add_argument("--sw4-actual", default=None)
    chk_p.add_argument("--sw4-probe-cmd", default=None)
    chk_p.add_argument("--rig-sw4-file", default=None)
    chk_p.add_argument("--deployment-file", default=None)

    sum_p = sub.add_parser("write-summary", help="Write structured JSON HIL run summary")
    sum_p.add_argument("--output", required=True)
    sum_p.add_argument("--verdict", required=True)
    sum_p.add_argument("--exit-code", type=int, required=True)
    sum_p.add_argument("--board", required=True)
    sum_p.add_argument("--lane", required=True)
    sum_p.add_argument("--sw4-json", default="")
    sum_p.add_argument("--coprocessor-json", default="")
    sum_p.add_argument("--cases-file", default="")
    sum_p.add_argument("--skip-reason", default="")
    return parser


def main(argv: list[str] | None = None) -> int:
    """CLI entrypoint for hil_lane_guard.py."""
    parser = _build_parser()
    args = parser.parse_args(argv)
    dispatch = {
        "validate": _cmd_validate,
        "resolve-lane": _cmd_resolve_lane,
        "discover-apps": _cmd_discover_apps,
        "check-sw4": _cmd_check_sw4,
        "write-summary": _cmd_write_summary,
    }
    try:
        return dispatch[args.command](args)
    except LaneSchemaError as exc:
        print(f"hil_lane_guard.py: {exc}", file=sys.stderr)
        return EXIT_USAGE_ERROR


if __name__ == "__main__":
    sys.exit(main())
