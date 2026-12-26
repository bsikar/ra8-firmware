# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Schema validation, lane resolution, and dynamic app discovery for ci/hil-lanes.json."""

from __future__ import annotations

import json
import os
import re
from pathlib import Path
from typing import NoReturn

EXIT_PASS = 0
EXIT_FAIL = 1
EXIT_USAGE_ERROR = 2
EXIT_SKIP_PROBE = 77
EXIT_CONFIG_ERROR = 78

VALID_SWITCH_KEYS = ("1", "2", "3", "4", "5", "6", "7", "8")
VALID_SWITCH_VALUES = ("ON", "OFF")
REQUIRED_COPROC_FIELDS = (
    "device",
    "probe_case_id",
    "probe_app",
    "present_banner",
    "absent_banner_pattern",
)


class LaneSchemaError(ValueError):
    """Raised when ci/hil-lanes.json or a lane query is invalid."""


def fail_schema(message: str) -> NoReturn:
    """Raise LaneSchemaError with a diagnostic message."""
    raise LaneSchemaError(message)


def default_repo_root() -> Path:
    """Return the repository root derived from this module's location."""
    return Path(__file__).resolve().parents[2]


def default_lanes_config(repo_root: Path | None = None) -> Path:
    """Return the canonical path to ci/hil-lanes.json."""
    root = repo_root or default_repo_root()
    return root / "ci" / "hil-lanes.json"


def format_switches(switches: dict[str, str], keys: list[str] | None = None) -> str:
    """Format an SW4 switch map as a concise human-readable string."""
    order = keys or [k for k in VALID_SWITCH_KEYS if k in switches]
    return " ".join(f"SW4-{k}={switches[k]}" for k in order if k in switches)


def parse_pins_env_sw4(pins_env_path: Path) -> dict[str, str]:
    """Parse RA8_SW4_<n>=ON|OFF entries from a coprocessor pins.env file."""
    if not pins_env_path.is_file():
        fail_schema(f"missing pins_env_source file: {pins_env_path}")
    switches: dict[str, str] = {}
    for lineno, raw in enumerate(
        pins_env_path.read_text(encoding="utf-8", errors="replace").splitlines(), 1
    ):
        stripped = raw.strip()
        if not stripped or stripped.startswith("#") or "=" not in stripped:
            continue
        key, val = (part.strip() for part in stripped.split("=", 1))
        match = re.match(r"^RA8_SW4_([1-8])$", key)
        if not match:
            continue
        upper_val = val.upper()
        if upper_val not in VALID_SWITCH_VALUES:
            fail_schema(f"{pins_env_path}:{lineno}: invalid {key}={val!r}")
        switches[match.group(1)] = upper_val
    if not switches:
        fail_schema(f"{pins_env_path}: no RA8_SW4_<n> declarations found")
    return switches


def load_lanes_config(config_path: Path) -> dict[str, object]:
    """Load raw JSON from a hil-lanes.json declaration file."""
    try:
        raw = json.loads(config_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        fail_schema(f"failed to load lanes config {config_path}: {exc}")
    if not isinstance(raw, dict):
        fail_schema(f"{config_path}: root must be a JSON object")
    return raw


def _validate_verdicts(raw_verdicts: object) -> None:
    """Validate the top-level verdict-to-exit-code contract."""
    if not isinstance(raw_verdicts, dict):
        fail_schema("'verdicts' must be an object")
    expected_codes = {
        "PASS": EXIT_PASS,
        "FAIL": EXIT_FAIL,
        "USAGE_ERROR": EXIT_USAGE_ERROR,
        "SKIP": EXIT_PASS,
        "CONFIG_ERROR": EXIT_CONFIG_ERROR,
    }
    for name, expected_code in expected_codes.items():
        entry = raw_verdicts.get(name)
        exit_code = entry.get("exit_code") if isinstance(entry, dict) else None
        if isinstance(exit_code, bool) or exit_code != expected_code:
            fail_schema(f"verdicts.{name}.exit_code must be {expected_code}")
    skip_entry = raw_verdicts["SKIP"]
    probe_code = skip_entry.get("probe_exit_code") if isinstance(skip_entry, dict) else None
    if isinstance(probe_code, bool) or probe_code != EXIT_SKIP_PROBE:
        fail_schema(f"verdicts.SKIP.probe_exit_code must be {EXIT_SKIP_PROBE}")


def _validate_sw4_profile(
    board: str,
    profile_name: str,
    profile: object,
    repo_root: Path,
    *,
    check_pins_env: bool,
) -> None:
    """Validate one SW4 profile declaration and cross-check pins_env_source if present."""
    if not isinstance(profile, dict):
        fail_schema(f"boards.{board}.sw4_profiles.{profile_name} must be an object")
    switches = profile.get("switches")
    if not isinstance(switches, dict) or set(switches.keys()) != set(VALID_SWITCH_KEYS):
        fail_schema(f"boards.{board}.sw4_profiles.{profile_name}.switches must define SW4 1..8")
    for key, val in switches.items():
        if val not in VALID_SWITCH_VALUES:
            fail_schema(
                f"boards.{board}.sw4_profiles.{profile_name}.switches.{key} invalid: {val!r}"
            )
    defining = profile.get("lane_defining_switches")
    if (
        not isinstance(defining, list)
        or not defining
        or any(k not in VALID_SWITCH_KEYS for k in defining)
    ):
        fail_schema(f"boards.{board}.sw4_profiles.{profile_name}.lane_defining_switches invalid")
    pins_src = profile.get("pins_env_source")
    if pins_src is None:
        return
    if not isinstance(pins_src, str) or not pins_src:
        fail_schema(f"boards.{board}.sw4_profiles.{profile_name}.pins_env_source invalid")
    if not check_pins_env:
        return
    pins_path = repo_root / pins_src
    if pins_path.is_symlink():
        fail_schema(f"boards.{board}.sw4_profiles.{profile_name}.pins_env_source is a symlink")
    root_resolved = repo_root.resolve()
    try:
        pins_resolved = pins_path.resolve(strict=True)
        pins_resolved.relative_to(root_resolved)
    except (OSError, ValueError):
        fail_schema(
            f"boards.{board}.sw4_profiles.{profile_name}.pins_env_source escapes repo root: "
            f"{pins_src}"
        )
    pins_sw4 = parse_pins_env_sw4(pins_resolved)
    for key, expected_val in pins_sw4.items():
        if switches.get(key) != expected_val:
            fail_schema(
                f"boards.{board}.sw4_profiles.{profile_name}: SW4-{key}={switches.get(key)} "
                f"disagrees with {pins_src} (RA8_SW4_{key}={expected_val})"
            )


def _validate_coprocessor_probe(board: str, lane_name: str, probe: object) -> None:
    """Validate an optional pre-tier coprocessor_probe declaration."""
    if probe is None:
        return
    if not isinstance(probe, dict):
        fail_schema(f"boards.{board}.lanes.{lane_name}.coprocessor_probe must be object or null")
    for field in REQUIRED_COPROC_FIELDS:
        val = probe.get(field)
        if not isinstance(val, str) or not val.strip():
            fail_schema(f"boards.{board}.lanes.{lane_name}.coprocessor_probe.{field} required")
    if probe.get("on_absent") != "SKIP":
        fail_schema(f"boards.{board}.lanes.{lane_name}.coprocessor_probe.on_absent must be SKIP")


def _validate_board_entry(
    board: str,
    board_cfg: object,
    repo_root: Path,
    *,
    check_pins_env: bool,
) -> None:
    """Validate one board's SW4 profiles and lane definitions."""
    if not isinstance(board_cfg, dict):
        fail_schema(f"boards.{board} must be an object")
    sw4_profiles = board_cfg.get("sw4_profiles")
    lanes = board_cfg.get("lanes")
    default_lane = board_cfg.get("default_lane")
    if not isinstance(sw4_profiles, dict) or not isinstance(lanes, dict) or not lanes:
        fail_schema(f"boards.{board} must declare sw4_profiles and non-empty lanes")
    if not isinstance(default_lane, str) or default_lane not in lanes:
        fail_schema(f"boards.{board}.default_lane must name a declared lane")

    for profile_name, profile in sw4_profiles.items():
        _validate_sw4_profile(
            board, profile_name, profile, repo_root, check_pins_env=check_pins_env
        )

    for lane_name, lane in lanes.items():
        if not isinstance(lane, dict):
            fail_schema(f"boards.{board}.lanes.{lane_name} must be an object")
        roots = lane.get("app_roots")
        if not isinstance(roots, list) or not roots or any(not isinstance(r, str) for r in roots):
            fail_schema(f"boards.{board}.lanes.{lane_name}.app_roots must be non-empty list")
        req_profile = lane.get("required_sw4_profile")
        if req_profile is not None and req_profile not in sw4_profiles:
            fail_schema(
                f"boards.{board}.lanes.{lane_name}.required_sw4_profile "
                f"{req_profile!r} is not declared in sw4_profiles"
            )
        _validate_coprocessor_probe(board, lane_name, lane.get("coprocessor_probe"))


def validate_lanes_config(
    config_path: Path,
    repo_root: Path,
    *,
    check_pins_env: bool = True,
) -> dict[str, object]:
    """Load and strictly validate ci/hil-lanes.json."""
    data = load_lanes_config(config_path)
    schema_version = data.get("schema_version")
    if isinstance(schema_version, bool) or schema_version != 1:
        fail_schema(f"unsupported lanes schema_version: {schema_version!r}")
    _validate_verdicts(data.get("verdicts"))
    boards = data.get("boards")
    if not isinstance(boards, dict) or not boards:
        fail_schema("'boards' must be a non-empty object")
    for board, board_cfg in boards.items():
        _validate_board_entry(board, board_cfg, repo_root, check_pins_env=check_pins_env)
    return data


def get_board_cfg(lanes_cfg: dict[str, object], board: str) -> dict[str, object]:
    """Return the validated board entry or raise LaneSchemaError."""
    boards = lanes_cfg.get("boards")
    if not isinstance(boards, dict) or board not in boards:
        fail_schema(f"unsupported board '{board}' in hil-lanes.json")
    board_cfg = boards[board]
    if not isinstance(board_cfg, dict):
        fail_schema(f"invalid board config for '{board}'")
    return board_cfg


def resolve_profile_name(board_cfg: dict[str, object], raw_name: str) -> str | None:
    """Resolve a profile name or alias to its canonical profile key, or None."""
    needle = raw_name.strip().lower()
    if not needle:
        return None
    profiles = board_cfg.get("sw4_profiles")
    if not isinstance(profiles, dict):
        return None
    for canonical, entry in profiles.items():
        if canonical.lower() == needle:
            return str(canonical)
        if isinstance(entry, dict):
            aliases = entry.get("aliases", [])
            if isinstance(aliases, list) and any(
                isinstance(a, str) and a.lower() == needle for a in aliases
            ):
                return str(canonical)
    return None


def _resolve_lane_name_explicit(board_cfg: dict[str, object], raw_lane: str) -> str:
    """Resolve an explicit lane name or alias to its canonical lane key."""
    needle = raw_lane.strip().lower()
    lanes = board_cfg["lanes"]
    if not isinstance(lanes, dict):
        fail_schema("board config missing lanes")
    for canonical, entry in lanes.items():
        if canonical.lower() == needle:
            return str(canonical)
        if isinstance(entry, dict):
            aliases = entry.get("aliases", [])
            if isinstance(aliases, list) and any(
                isinstance(a, str) and a.lower() == needle for a in aliases
            ):
                return str(canonical)
    fail_schema(f"unknown lane '{raw_lane}' (available: {', '.join(sorted(lanes))})")


def _lane_for_path(board_cfg: dict[str, object], rel_path: str) -> str | None:
    """Return the canonical lane name owning rel_path, if any."""
    clean = rel_path.strip().strip("/")
    lanes = board_cfg["lanes"]
    if not isinstance(lanes, dict):
        return None
    for canonical, entry in lanes.items():
        if not isinstance(entry, dict):
            continue
        roots = entry.get("app_roots", [])
        if not isinstance(roots, list):
            continue
        for root in roots:
            norm_root = str(root).strip("/")
            if clean == norm_root or clean.startswith(f"{norm_root}/"):
                return str(canonical)
    return None


def resolve_lane(
    lanes_cfg: dict[str, object],
    board: str,
    *,
    lane_name: str | None = None,
    app_dir: str | None = None,
    case_ids: list[str] | None = None,
) -> dict[str, object]:
    """Resolve canonical lane metadata, required SW4 profile, and coprocessor probe."""
    board_cfg = get_board_cfg(lanes_cfg, board)
    canonical_lane: str | None = None

    if lane_name:
        canonical_lane = _resolve_lane_name_explicit(board_cfg, lane_name)
    elif app_dir:
        canonical_lane = _lane_for_path(board_cfg, app_dir)
        if canonical_lane is None:
            fail_schema(f"app directory '{app_dir}' does not match any lane for board '{board}'")
    elif case_ids:
        matched_lanes = {
            lane for cid in case_ids if (lane := _lane_for_path(board_cfg, cid)) is not None
        }
        if len(matched_lanes) > 1:
            fail_schema(
                f"board '{board}' manifest mixes cases from incompatible lanes: "
                f"{', '.join(sorted(matched_lanes))}"
            )
        if len(matched_lanes) == 1:
            canonical_lane = next(iter(matched_lanes))

    if canonical_lane is None:
        canonical_lane = str(board_cfg["default_lane"])

    lanes = board_cfg["lanes"]
    if not isinstance(lanes, dict) or not isinstance(lanes.get(canonical_lane), dict):
        fail_schema(f"board '{board}' lane '{canonical_lane}' invalid")
    lane_entry = lanes[canonical_lane]

    req_profile = lane_entry.get("required_sw4_profile")
    switches: dict[str, str] | None = None
    defining: list[str] = []
    if isinstance(req_profile, str):
        profiles = board_cfg.get("sw4_profiles")
        if isinstance(profiles, dict) and isinstance(profiles.get(req_profile), dict):
            prof = profiles[req_profile]
            switches = dict(prof["switches"])
            defining = list(prof["lane_defining_switches"])

    return {
        "board": board,
        "lane": canonical_lane,
        "description": lane_entry.get("description", ""),
        "app_roots": list(lane_entry["app_roots"]),
        "required_sw4_profile": req_profile,
        "required_sw4_switches": switches,
        "lane_defining_switches": defining,
        "coprocessor_probe": lane_entry.get("coprocessor_probe"),
    }


def discover_lane_apps(
    lanes_cfg: dict[str, object],
    board: str,
    lane_name: str,
    repo_root: Path,
) -> list[str]:
    """Dynamically discover all non-excluded verify.zon app IDs under the lane's declared app_roots."""
    resolved = resolve_lane(lanes_cfg, board, lane_name=lane_name)
    found: set[str] = set()
    root_resolved = repo_root.resolve()
    app_roots = resolved["app_roots"]
    if not isinstance(app_roots, list):
        fail_schema("lane app_roots must be a list")

    for raw_root in app_roots:
        root_dir = (repo_root / str(raw_root)).resolve()
        if root_resolved not in root_dir.parents and root_dir != root_resolved:
            fail_schema(f"lane app_root escapes repo root: {raw_root}")
        if not root_dir.is_dir():
            fail_schema(f"lane app_root does not exist: {root_dir}")
        for dirpath, dirnames, filenames in os.walk(root_dir):
            dirnames[:] = sorted(d for d in dirnames if d != "build" and not d.startswith("."))
            if "verify.zon" in filenames:
                conf_path = Path(dirpath) / "verify.zon"
                try:
                    conf_resolved = conf_path.resolve(strict=True)
                    conf_resolved.relative_to(root_resolved)
                except (OSError, ValueError):
                    fail_schema(f"verify.zon symlink escapes repo root: {conf_path}")
                if ".exclude =" in conf_resolved.read_text(encoding="utf-8", errors="replace"):
                    continue
                case_id = Path(dirpath).resolve().relative_to(root_resolved).as_posix()
                found.add(case_id)
    return sorted(found)
