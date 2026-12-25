#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Validate and resolve unified CI emulator and HIL configuration."""

from __future__ import annotations

import argparse
import hashlib
import ipaddress
import json
import os
import re
import shlex
import sys
from pathlib import Path
from typing import NoReturn

sys.path.insert(0, str(Path(__file__).resolve().parent))
import eil_pin

SUPPORTED_BOARDS = ("ek-ra8d2", "fpb-ra8e1", "fpb-ra4t1")
SUPPORTED_HIL_MODES = (
    "jlink_memprobe",
    "uart_scrape",
    "rtt_scrape",
    "hil_eth_tcp",
    "c6_camera_livestream",
)
SUPPORTED_ETH_PROTOS = ("tcp", "udp", "http")
MAX_CAMERA_DIMENSION = 4096
SYMBOL_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")
CANONICAL_PATH_RE = re.compile(r"^[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)+$")
ROOT_PATH_RE = re.compile(r"^[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)*$")
COMMIT_SHA_RE = re.compile(r"^[0-9a-fA-F]{40}$")
DURATION_RE = re.compile(r"^[1-9][0-9]*(?:s|m|h)$")
ARTIFACT_KEY_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,180}$")
BOARD_SEGMENT_RE = re.compile(r"^[a-z0-9][a-z0-9_-]{1,31}$")
MIN_BAUD = 1200
MAX_BAUD = 4000000
MAX_PROBE_SECONDS = 300
MAX_UART_TIMEOUT_S = 3600
MAX_KEY_SLUG_LEN = 160


class ConfigError(ValueError):
    """Raised when ci/ci-config.json or any referenced hil.conf is invalid."""


def _fail(message: str) -> NoReturn:
    """Raise ConfigError with the provided diagnostic message."""
    raise ConfigError(message)


def validate_canonical_case_id(case_id: object, *, context: str = "case id") -> str:
    """Validate that case_id is a strict repo-relative POSIX path (never a flat basename)."""
    if not isinstance(case_id, str) or not case_id:
        _fail(f"{context}: must be a non-empty string")
    if "\\" in case_id or case_id.startswith("/") or case_id.endswith("/"):
        _fail(f"{context} '{case_id}': must be a relative POSIX path")
    if any(part in ("", ".", "..") for part in case_id.split("/")):
        _fail(f"{context} '{case_id}': contains invalid path segment")
    if "/" not in case_id:
        _fail(f"{context} '{case_id}': must be a repo-relative path, not a flat basename")
    if not CANONICAL_PATH_RE.match(case_id):
        _fail(f"{context} '{case_id}': contains unsupported characters")
    return case_id


def validate_repo_relative_dir(path_str: object, repo_root: Path, *, context: str) -> Path:
    """Validate a repo-relative directory path and ensure it exists inside repo_root."""
    if not isinstance(path_str, str) or not path_str:
        _fail(f"{context}: must be a non-empty string")
    if "\\" in path_str or path_str.startswith("/") or path_str.endswith("/"):
        _fail(f"{context} '{path_str}': must be a relative POSIX path")
    if any(part in ("", ".", "..") for part in path_str.split("/")):
        _fail(f"{context} '{path_str}': contains invalid path segment")
    if not ROOT_PATH_RE.match(path_str):
        _fail(f"{context} '{path_str}': contains unsupported characters")
    resolved = (repo_root / path_str).resolve()
    root_resolved = repo_root.resolve()
    if root_resolved not in resolved.parents and resolved != root_resolved:
        _fail(f"{context} '{path_str}': escapes repository root")
    if not resolved.is_dir():
        _fail(f"{context} '{path_str}': directory does not exist")
    return resolved


def artifact_key_for_case(case_id: str) -> str:
    """Return a collision-free flat filename key encoding the repo-relative path and SHA-256."""
    canonical = validate_canonical_case_id(case_id)
    digest = hashlib.sha256(canonical.encode("utf-8")).hexdigest()[:12]
    slug = re.sub(r"[^A-Za-z0-9._-]+", "--", canonical.replace("/", "--")).strip("._-")
    if not slug:
        slug = "case"
    if len(slug) > MAX_KEY_SLUG_LEN:
        slug = slug[:MAX_KEY_SLUG_LEN].rstrip("._-")
    key = f"{slug}-{digest}"
    if not ARTIFACT_KEY_RE.match(key):
        _fail(f"generated invalid artifact key '{key}' for '{canonical}'")
    return key


def parse_hil_conf(conf_path: Path) -> dict[str, str]:
    """Parse shell-style KEY=VALUE pairs from a hil.conf file without executing shell."""
    if not conf_path.is_file():
        _fail(f"missing hil.conf: {conf_path}")
    values: dict[str, str] = {}
    lines = conf_path.read_text(encoding="utf-8", errors="replace").splitlines()
    for lineno, raw in enumerate(lines, 1):
        stripped = raw.strip()
        if not stripped or stripped.startswith("#"):
            continue
        if "=" not in stripped:
            _fail(f"{conf_path}:{lineno}: expected KEY=VALUE line")
        key, raw_val = stripped.split("=", 1)
        key = key.strip()
        if not re.match(r"^[A-Z0-9_]+$", key):
            _fail(f"{conf_path}:{lineno}: invalid variable name '{key}'")
        raw_val = raw_val.strip()
        if not raw_val:
            values[key] = ""
            continue
        try:
            tokens = shlex.split(raw_val, comments=True, posix=True)
        except ValueError as exc:
            _fail(f"{conf_path}:{lineno}: parse error: {exc}")
        values[key] = " ".join(tokens) if len(tokens) > 1 else (tokens[0] if tokens else "")
    return values


def _parse_int(value: object, *, field: str, minimum: int, maximum: int | None = None) -> int:
    if isinstance(value, bool):
        _fail(f"{field}: expected integer, got bool")
    if not isinstance(value, (int, str)):
        _fail(f"{field}: expected integer, got {value!r}")
    try:
        parsed = int(value)
    except ValueError:
        _fail(f"{field}: expected integer, got {value!r}")
    if parsed < minimum or (maximum is not None and parsed > maximum):
        _fail(f"{field}: {parsed} out of valid range")
    return parsed


def _parse_bool(value: object, *, field: str) -> bool:
    if isinstance(value, bool):
        return value
    if isinstance(value, str):
        lowered = value.strip().lower()
        if lowered in ("1", "true", "yes", "on"):
            return True
        if lowered in ("0", "false", "no", "off"):
            return False
    _fail(f"{field}: expected boolean, got {value!r}")


def _validate_cache_url(raw_url: object, *, field: str) -> str:
    if not isinstance(raw_url, str):
        _fail(f"{field} must be a string")
    candidate = raw_url.strip()
    if candidate not in ("auto", "off", "") and not candidate.startswith(("http://", "https://")):
        _fail(f"{field} must be 'auto', 'off', '', or http(s) URL, got {candidate!r}")
    if any(ch.isspace() for ch in candidate):
        _fail(f"{field} contains whitespace: {candidate!r}")
    return candidate


def _validate_emulator_section(
    emu: object, *, harness_commit: str | None = None
) -> dict[str, object]:
    if not isinstance(emu, dict):
        _fail("'emulator' must be an object")
    commit = emu.get("commit")
    if commit is None:
        if harness_commit is None:
            _fail(
                "emulator.commit must be a 40-hex SHA unless "
                "tools/eil_harness/build.zig.zon is present"
            )
        resolved_commit: str | None = harness_commit
    else:
        if not isinstance(commit, str) or not COMMIT_SHA_RE.match(commit):
            _fail(f"emulator.commit must be a 40-hex SHA, got {commit!r}")
        resolved_commit = commit.lower()
        try:
            eil_pin.validate_pin_coherence(resolved_commit, harness_commit)
        except ValueError as exc:
            _fail(str(exc))
    force_recompile = emu.get("force_recompile", False)
    if not isinstance(force_recompile, bool):
        _fail("emulator.force_recompile must be a boolean")
    cache_url = _validate_cache_url(emu.get("cache_url", "auto"), field="emulator.cache_url")
    try:
        eil_engine = eil_pin.validate_eil_engine(emu.get("eil_engine", "legacy"))
    except ValueError as exc:
        _fail(str(exc))
    return {
        "commit": resolved_commit,
        "pin_source": "eil_harness_zon" if harness_commit is not None else "ci_config",
        "eil_harness_commit": harness_commit,
        "eil_engine": eil_engine,
        "force_recompile": force_recompile,
        "cache_url": cache_url,
    }

def _discover_hil_dirs(root_dir: Path) -> list[Path]:
    found: list[Path] = []
    for dirpath, dirnames, filenames in os.walk(root_dir):
        dirnames[:] = sorted(d for d in dirnames if d != "build" and not d.startswith("."))
        if "hil.conf" in filenames:
            found.append(Path(dirpath))
    return sorted(found)


def _populate_memprobe_fields(
    record: dict[str, object],
    case_id: str,
    conf: dict[str, str],
    ovr: dict[str, object],
) -> None:
    symbol = ovr.get("symbol", conf.get("HIL_PROBE_SYMBOL", ""))
    if not isinstance(symbol, str) or not symbol.strip():
        _fail(f"case '{case_id}': jlink_memprobe requires HIL_PROBE_SYMBOL")
    min_advance = _parse_int(
        ovr.get("min_advance", conf.get("HIL_PROBE_MIN_ADVANCE", 5)),
        field=f"{case_id}.min_advance",
        minimum=1,
    )
    seconds = _parse_int(
        ovr.get("seconds", conf.get("HIL_PROBE_SECONDS", 3)),
        field=f"{case_id}.seconds",
        minimum=1,
        maximum=MAX_PROBE_SECONDS,
    )
    failure_symbol = ovr.get("failure_symbol", conf.get("HIL_PROBE_FAILURE_SYMBOL", ""))
    max_failure_raw = ovr.get("max_failure_advance", conf.get("HIL_PROBE_MAX_FAILURE", ""))
    if max_failure_raw != "" and not failure_symbol:
        _fail(f"case '{case_id}': max_failure_advance requires failure_symbol")
    record["symbol"] = symbol.strip()
    record["min_advance"] = min_advance
    record["seconds"] = seconds
    fsym = failure_symbol.strip() if isinstance(failure_symbol, str) else ""
    record["failure_symbol"] = fsym
    if fsym:
        record["max_failure_advance"] = _parse_int(
            max_failure_raw if max_failure_raw != "" else 0,
            field=f"{case_id}.max_failure_advance",
            minimum=0,
        )
    else:
        record["max_failure_advance"] = None


def _populate_uart_fields(
    record: dict[str, object],
    case_id: str,
    conf: dict[str, str],
    board_cfg: dict[str, object],
    ovr: dict[str, object],
) -> None:
    expect = ovr.get("expect", conf.get("HIL_EXPECT", ""))
    if not isinstance(expect, str) or not expect:
        _fail(f"case '{case_id}': uart_scrape requires HIL_EXPECT")
    expect_negative = ovr.get("expect_negative", conf.get("HIL_EXPECT_NEGATIVE", ""))
    if not isinstance(expect_negative, str):
        _fail(f"case '{case_id}': expect_negative must be a string")
    timeout_s = _parse_int(
        ovr.get("timeout_s", conf.get("HIL_TIMEOUT_S", 10)),
        field=f"{case_id}.timeout_s",
        minimum=1,
        maximum=MAX_UART_TIMEOUT_S,
    )
    baud = _parse_int(
        ovr.get("baud", board_cfg.get("uart_baud", 115200)),
        field=f"{case_id}.baud",
        minimum=MIN_BAUD,
        maximum=MAX_BAUD,
    )
    serial_device = ovr.get("serial_device", board_cfg.get("uart_device"))
    if not isinstance(serial_device, str) or not serial_device.startswith("/dev/"):
        _fail(f"case '{case_id}': uart_scrape requires a valid board uart_device or serial_device")
    record["expect"] = expect
    record["expect_negative"] = expect_negative
    record["timeout_s"] = timeout_s
    record["baud"] = baud
    record["serial_device"] = serial_device
    record["expect_short_ok"] = _parse_bool(
        ovr.get("expect_short_ok", conf.get("HIL_EXPECT_SHORT_OK", "0")),
        field=f"{case_id}.expect_short_ok",
    )
    provision_wifi = _parse_bool(
        ovr.get("provision_wifi", conf.get("HIL_PROVISION_WIFI", "0")),
        field=f"{case_id}.provision_wifi",
    )
    if provision_wifi:
        record["provision_wifi"] = True


def _populate_rtt_fields(
    record: dict[str, object],
    case_id: str,
    conf: dict[str, str],
    ovr: dict[str, object],
) -> None:
    expect = ovr.get("expect", conf.get("HIL_EXPECT", ""))
    if not isinstance(expect, str) or not expect:
        _fail(f"case '{case_id}': rtt_scrape requires HIL_EXPECT")
    expect_negative = ovr.get("expect_negative", conf.get("HIL_EXPECT_NEGATIVE", ""))
    if not isinstance(expect_negative, str):
        _fail(f"case '{case_id}': expect_negative must be a string")
    buf_sym = ovr.get("rtt_buf_symbol", conf.get("HIL_RTT_BUF_SYMBOL", "s_rtt_up_buf"))
    if not isinstance(buf_sym, str) or not SYMBOL_RE.match(buf_sym.strip()):
        _fail(f"case '{case_id}': rtt_scrape invalid HIL_RTT_BUF_SYMBOL {buf_sym!r}")
    buf_bytes = _parse_int(
        ovr.get("rtt_buf_bytes", conf.get("HIL_RTT_BUF_BYTES", 128)),
        field=f"{case_id}.rtt_buf_bytes",
        minimum=1,
        maximum=65536,
    )
    timeout_s = _parse_int(
        ovr.get("timeout_s", conf.get("HIL_TIMEOUT_S", 10)),
        field=f"{case_id}.timeout_s",
        minimum=1,
        maximum=MAX_UART_TIMEOUT_S,
    )
    record["expect"] = expect
    record["expect_negative"] = expect_negative
    record["rtt_buf_symbol"] = buf_sym.strip()
    record["rtt_buf_bytes"] = buf_bytes
    record["timeout_s"] = timeout_s
    record["expect_short_ok"] = _parse_bool(
        ovr.get("expect_short_ok", conf.get("HIL_EXPECT_SHORT_OK", "0")),
        field=f"{case_id}.expect_short_ok",
    )


def _populate_eth_fields(
    record: dict[str, object],
    case_id: str,
    conf: dict[str, str],
    ovr: dict[str, object],
) -> None:
    raw_ip = ovr.get("board_ip", conf.get("HIL_BOARD_IP", ""))
    if not isinstance(raw_ip, str) or not raw_ip.strip():
        _fail(f"case '{case_id}': hil_eth_tcp requires HIL_BOARD_IP")
    raw_ip = raw_ip.strip()
    try:
        parsed_ip = ipaddress.IPv4Address(raw_ip)
    except ipaddress.AddressValueError as exc:
        _fail(f"case '{case_id}': invalid HIL_BOARD_IP {raw_ip!r}: {exc}")
    if str(parsed_ip) != raw_ip or parsed_ip.is_unspecified or parsed_ip.is_multicast:
        _fail(f"case '{case_id}': invalid canonical IPv4 HIL_BOARD_IP {raw_ip!r}")
    port = _parse_int(
        ovr.get("port", conf.get("HIL_PORT", 7)),
        field=f"{case_id}.port",
        minimum=1,
        maximum=65535,
    )
    proto = ovr.get("proto", conf.get("HIL_PROTO", "tcp"))
    if not isinstance(proto, str) or proto.strip().lower() not in SUPPORTED_ETH_PROTOS:
        _fail(f"case '{case_id}': unsupported HIL_PROTO {proto!r}")
    payload_bytes = _parse_int(
        ovr.get("payload_bytes", conf.get("HIL_PAYLOAD_BYTES", 256)),
        field=f"{case_id}.payload_bytes",
        minimum=1,
        maximum=65536,
    )
    boot_timeout_s = _parse_int(
        ovr.get("boot_timeout_s", conf.get("HIL_BOOT_TIMEOUT_S", 25)),
        field=f"{case_id}.boot_timeout_s",
        minimum=1,
        maximum=300,
    )
    probe_timeout_s = _parse_int(
        ovr.get("probe_timeout_s", conf.get("HIL_PROBE_TIMEOUT_S", 15)),
        field=f"{case_id}.probe_timeout_s",
        minimum=1,
        maximum=300,
    )
    record["board_ip"] = raw_ip
    record["port"] = port
    record["proto"] = proto.strip().lower()
    record["payload_bytes"] = payload_bytes
    record["boot_timeout_s"] = boot_timeout_s
    record["probe_timeout_s"] = probe_timeout_s


def _populate_camera_livestream_fields(
    record: dict[str, object],
    case_id: str,
    conf: dict[str, str],
    ovr: dict[str, object],
) -> None:
    """Populate c6_camera_livestream verifier fields from hil.conf or override."""
    record["self_build"] = _parse_bool(
        ovr.get("self_build", conf.get("HIL_SELF_BUILD", "0")),
        field=f"{case_id}.self_build",
    )
    record["frame_width"] = _parse_int(
        ovr.get("frame_width", conf.get("HIL_FRAME_WIDTH", 320)),
        field=f"{case_id}.frame_width",
        minimum=1,
        maximum=MAX_CAMERA_DIMENSION,
    )
    record["frame_height"] = _parse_int(
        ovr.get("frame_height", conf.get("HIL_FRAME_HEIGHT", 240)),
        field=f"{case_id}.frame_height",
        minimum=1,
        maximum=MAX_CAMERA_DIMENSION,
    )


def _build_case_record(
    case_id: str,
    repo_root: Path,
    board_cfg: dict[str, object],
    override: dict[str, object] | None = None,
) -> dict[str, object]:
    app_dir = repo_root / case_id
    if not app_dir.is_dir():
        _fail(f"case '{case_id}': app directory does not exist")
    conf_path = app_dir / "hil.conf"
    if not conf_path.is_file():
        _fail(f"case '{case_id}': missing hil.conf")
    conf = parse_hil_conf(conf_path)

    ovr = override or {}
    mode = ovr.get("mode", conf.get("HIL_MODE", ""))
    if mode not in SUPPORTED_HIL_MODES:
        _fail(f"case '{case_id}': unsupported HIL mode {mode!r}")

    app_name = app_dir.name
    elf_rel = ovr.get("elf", f"{case_id}/build/{app_name}.elf")
    if not isinstance(elf_rel, str) or not elf_rel or elf_rel.startswith("/") or "\\" in elf_rel:
        _fail(f"case '{case_id}': invalid elf path {elf_rel!r}")
    if any(part in ("", ".", "..") for part in elf_rel.split("/")):
        _fail(f"case '{case_id}': invalid elf path {elf_rel!r}")

    record: dict[str, object] = {
        "id": case_id,
        "artifact_key": artifact_key_for_case(case_id),
        "app_name": app_name,
        "elf": elf_rel,
        "mode": mode,
    }
    record["post_power_cycle_halt"] = _parse_bool(
        ovr.get("post_power_cycle_halt", conf.get("HIL_POST_POWER_CYCLE_HALT", "0")),
        field=f"{case_id}.post_power_cycle_halt",
    )
    if mode == "jlink_memprobe":
        _populate_memprobe_fields(record, case_id, conf, ovr)
    elif mode == "uart_scrape":
        _populate_uart_fields(record, case_id, conf, board_cfg, ovr)
    elif mode == "rtt_scrape":
        _populate_rtt_fields(record, case_id, conf, ovr)
    elif mode == "hil_eth_tcp":
        _populate_eth_fields(record, case_id, conf, ovr)
    else:
        _populate_camera_livestream_fields(record, case_id, conf, ovr)
    return record


def _normalize_excludes(board: str, exclude: object, repo_root: Path) -> dict[str, str]:
    if not isinstance(exclude, dict):
        _fail(f"hil.{board}.selectors.exclude must be an object")
    normalized: dict[str, str] = {}
    for raw_path, reason in exclude.items():
        canon = validate_canonical_case_id(raw_path, context=f"hil.{board}.selectors.exclude")
        if not isinstance(reason, str) or not reason.strip():
            _fail(f"hil.{board}.selectors.exclude['{canon}']: reason must be non-empty")
        app_dir = repo_root / canon
        if not app_dir.is_dir() or not (app_dir / "hil.conf").is_file():
            _fail(f"hil.{board}.selectors.exclude['{canon}']: missing app directory or hil.conf")
        normalized[canon] = reason.strip()
    return normalized


def _select_board_cases(
    board: str,
    board_cfg: dict[str, object],
    repo_root: Path,
) -> dict[str, dict[str, object]]:
    selectors = board_cfg.get("selectors")
    if selectors is None:
        selectors = {"roots": [], "modes": [], "exclude": {}}
    if not isinstance(selectors, dict):
        _fail(f"hil.{board}.selectors must be an object")

    roots = selectors.get("roots", [])
    modes = selectors.get("modes", [])
    if not isinstance(roots, list) or not isinstance(modes, list):
        _fail(f"hil.{board}.selectors has invalid field types")

    for mode in modes:
        if mode not in SUPPORTED_HIL_MODES:
            _fail(f"hil.{board}.selectors.modes: unsupported mode {mode!r}")

    normalized_excludes = _normalize_excludes(board, selectors.get("exclude", {}), repo_root)

    selected_map: dict[str, dict[str, object]] = {}
    for raw_root in roots:
        root_dir = validate_repo_relative_dir(
            raw_root, repo_root, context=f"hil.{board}.selectors.roots"
        )
        for app_dir in _discover_hil_dirs(root_dir):
            case_id = app_dir.relative_to(repo_root).as_posix()
            validate_canonical_case_id(case_id, context=f"discovered case under {raw_root}")
            if case_id in selected_map:
                _fail(f"hil.{board}: duplicate canonical case id '{case_id}' from selectors")
            if case_id in normalized_excludes:
                continue
            conf = parse_hil_conf(app_dir / "hil.conf")
            if conf.get("HIL_MODE", "") not in modes:
                continue
            selected_map[case_id] = _build_case_record(case_id, repo_root, board_cfg)
    return selected_map


def _apply_explicit_cases(
    board: str,
    board_cfg: dict[str, object],
    selected_map: dict[str, dict[str, object]],
    repo_root: Path,
) -> None:
    explicit_cases = board_cfg.get("cases", [])
    if not isinstance(explicit_cases, list):
        _fail(f"hil.{board}.cases must be a list")

    seen_explicit: set[str] = set()
    for idx, entry in enumerate(explicit_cases):
        if not isinstance(entry, dict):
            _fail(f"hil.{board}.cases[{idx}] must be an object")
        case_id = validate_canonical_case_id(
            entry.get("id"), context=f"hil.{board}.cases[{idx}].id"
        )
        if case_id in seen_explicit:
            _fail(f"hil.{board}: duplicate canonical case id '{case_id}' in cases")
        seen_explicit.add(case_id)

        enabled = entry.get("enabled", True)
        if not isinstance(enabled, bool):
            _fail(f"hil.{board}.cases[{idx}].enabled must be a boolean")
        is_override = entry.get("override", False)
        if not isinstance(is_override, bool):
            _fail(f"hil.{board}.cases[{idx}].override must be a boolean")
        if case_id in selected_map and not is_override:
            _fail(
                f"hil.{board}: duplicate canonical case id '{case_id}' "
                "(set override: true to override)"
            )
        if not enabled:
            reason = entry.get("reason", "")
            if not isinstance(reason, str) or not reason.strip():
                _fail(f"hil.{board}.cases[{idx}] ('{case_id}'): disabled case requires reason")
            app_dir = repo_root / case_id
            if not app_dir.is_dir() or not (app_dir / "hil.conf").is_file():
                _fail(f"case '{case_id}': missing app directory or hil.conf")
            selected_map.pop(case_id, None)
            continue
        selected_map[case_id] = _build_case_record(case_id, repo_root, board_cfg, override=entry)


def _resolve_recovery_elf(board: str, resolved_cases: list[dict[str, object]]) -> str | None:
    """Resolve the blink recovery ELF filename when any case sets post_power_cycle_halt."""
    if not any(bool(rec.get("post_power_cycle_halt")) for rec in resolved_cases):
        return None
    board_under = board.replace("-", "_")
    preferred_id = f"examples/{board_under}/hw_validated/hil/blink"
    recovery_case = next((rec for rec in resolved_cases if rec["id"] == preferred_id), None)
    if recovery_case is None:
        blink_candidates = [rec for rec in resolved_cases if rec["app_name"] == "blink"]
        if len(blink_candidates) == 1:
            recovery_case = blink_candidates[0]
    if recovery_case is None:
        _fail(
            f"hil.{board}: post_power_cycle_halt requires active blink recovery case "
            f"({preferred_id})"
        )
    return f"{recovery_case['artifact_key']}.elf"


def resolve_board_hil(
    config_data: dict[str, object], board: str, repo_root: Path
) -> dict[str, object]:
    """Validate and resolve all active HIL cases for one board."""
    if not BOARD_SEGMENT_RE.match(board) or board not in SUPPORTED_BOARDS:
        _fail(f"unsupported board '{board}' (expected {', '.join(SUPPORTED_BOARDS)})")
    hil = config_data.get("hil")
    if not isinstance(hil, dict) or board not in hil:
        _fail(f"missing hil.{board} section")
    board_cfg = hil[board]
    if not isinstance(board_cfg, dict):
        _fail(f"hil.{board} must be an object")

    uart_device = board_cfg.get("uart_device")
    if uart_device is not None and (
        not isinstance(uart_device, str) or not uart_device.startswith("/dev/")
    ):
        _fail(f"hil.{board}.uart_device must be null or /dev/... path")
    uart_baud = _parse_int(
        board_cfg.get("uart_baud", 115200),
        field=f"hil.{board}.uart_baud",
        minimum=MIN_BAUD,
        maximum=MAX_BAUD,
    )
    lease_duration = board_cfg.get("lease_duration", "30m")
    if not isinstance(lease_duration, str) or not DURATION_RE.match(lease_duration):
        _fail(f"hil.{board}.lease_duration invalid: {lease_duration!r}")

    selected_map = _select_board_cases(board, board_cfg, repo_root)
    _apply_explicit_cases(board, board_cfg, selected_map, repo_root)

    resolved_cases = [selected_map[k] for k in sorted(selected_map)]
    if not resolved_cases:
        _fail(f"hil.{board}: resolved zero active HIL cases")

    seen_keys: dict[str, str] = {}
    for rec in resolved_cases:
        key = str(rec["artifact_key"])
        cid = str(rec["id"])
        if key in seen_keys:
            _fail(
                f"hil.{board}: duplicate artifact_key '{key}' "
                f"between '{seen_keys[key]}' and '{cid}'"
            )
        seen_keys[key] = cid

    recovery_elf = _resolve_recovery_elf(board, resolved_cases)

    out: dict[str, object] = {
        "schema_version": 1,
        "board": board,
        "uart_device": uart_device,
        "uart_baud": uart_baud,
        "lease_duration": lease_duration,
        "cases": resolved_cases,
    }
    if recovery_elf is not None:
        out["recovery_elf"] = recovery_elf
    return out


def _load_lane_guard() -> object:
    """Import scripts/hil/hil_lane_guard.py for shared lane schema and discovery."""
    hil_dir = str(Path(__file__).resolve().parent.parent / "scripts" / "hil")
    if hil_dir not in sys.path:
        sys.path.insert(0, hil_dir)
    import hil_lane_guard  # noqa: PLC0415 -- local sibling tool module

    return hil_lane_guard


def _load_lanes_for_repo(
    repo_root: Path,
    lanes_config: Path | None = None,
) -> tuple[object, dict[str, object]]:
    """Load and validate hil-lanes.json for repo_root, falling back to committed default."""
    guard = _load_lane_guard()
    if lanes_config is not None:
        try:
            return (
                guard,
                guard.validate_lanes_config(
                    lanes_config,
                    repo_root,
                    check_pins_env=(repo_root / "coprocessor/esp32c6/pins.env").is_file(),
                ),
            )
        except guard.LaneSchemaError as exc:
            _fail(f"invalid hil-lanes.json: {exc}")
    repo_lanes = repo_root / "ci" / "hil-lanes.json"
    if repo_lanes.is_file():
        try:
            return (
                guard,
                guard.validate_lanes_config(
                    repo_lanes,
                    repo_root,
                    check_pins_env=(repo_root / "coprocessor/esp32c6/pins.env").is_file(),
                ),
            )
        except guard.LaneSchemaError as exc:
            _fail(f"invalid hil-lanes.json: {exc}")
    fallback_lanes = Path(__file__).resolve().parent / "hil-lanes.json"
    try:
        return (
            guard,
            guard.validate_lanes_config(fallback_lanes, repo_root, check_pins_env=False),
        )
    except guard.LaneSchemaError as exc:
        _fail(f"invalid default hil-lanes.json: {exc}")


def _attach_lane_metadata(
    manifest: dict[str, object],
    lane_info: dict[str, object],
    resolved_cases: list[dict[str, object]],
) -> dict[str, object]:
    """Attach canonical lane, SW4 profile, and coprocessor_probe metadata to a manifest."""
    manifest["lane"] = lane_info["lane"]
    manifest["sw4_profile"] = lane_info["required_sw4_profile"]
    if lane_info["required_sw4_switches"] is not None:
        manifest["sw4_switches"] = lane_info["required_sw4_switches"]
    coproc = lane_info.get("coprocessor_probe")
    if isinstance(coproc, dict):
        coproc_out = dict(coproc)
        probe_case = next(
            (rec for rec in resolved_cases if rec["id"] == coproc_out.get("probe_case_id")),
            None,
        )
        if probe_case is not None:
            coproc_out["probe_elf"] = probe_case["elf"]
            coproc_out["probe_artifact_key"] = probe_case["artifact_key"]
        manifest["coprocessor_probe"] = coproc_out
    return manifest


def resolve_board_hil_lane(
    config_data: dict[str, object],
    board: str,
    repo_root: Path,
    *,
    lane: str | None = None,
    lanes_config: Path | None = None,
) -> dict[str, object]:
    """Resolve a board HIL manifest for the requested lane (default or dynamically discovered)."""
    guard, lanes_cfg = _load_lanes_for_repo(repo_root, lanes_config)
    try:
        lane_info = guard.resolve_lane(lanes_cfg, board, lane_name=lane)
    except guard.LaneSchemaError as exc:
        _fail(str(exc))

    canonical_lane = str(lane_info["lane"])
    default_lane = str(lanes_cfg["boards"][board]["default_lane"])
    if canonical_lane == default_lane:
        manifest = resolve_board_hil(config_data, board, repo_root)
        cases = manifest["cases"]
        if not isinstance(cases, list):
            _fail(f"hil.{board}: invalid resolved cases")
        return _attach_lane_metadata(manifest, lane_info, cases)

    hil = config_data.get("hil")
    if not isinstance(hil, dict) or board not in hil or not isinstance(hil[board], dict):
        _fail(f"missing hil.{board} section")
    board_cfg = hil[board]
    uart_device = board_cfg.get("uart_device")
    uart_baud = _parse_int(
        board_cfg.get("uart_baud", 115200),
        field=f"hil.{board}.uart_baud",
        minimum=MIN_BAUD,
        maximum=MAX_BAUD,
    )
    lease_duration = board_cfg.get("lease_duration", "30m")
    if not isinstance(lease_duration, str) or not DURATION_RE.match(lease_duration):
        _fail(f"hil.{board}.lease_duration invalid: {lease_duration!r}")

    try:
        discovered_ids = guard.discover_lane_apps(lanes_cfg, board, canonical_lane, repo_root)
    except guard.LaneSchemaError as exc:
        _fail(str(exc))
    if not discovered_ids:
        _fail(f"hil.{board} lane '{canonical_lane}': discovered zero HIL cases")

    resolved_cases = [_build_case_record(cid, repo_root, board_cfg) for cid in discovered_ids]
    manifest: dict[str, object] = {
        "schema_version": 1,
        "board": board,
        "uart_device": uart_device,
        "uart_baud": uart_baud,
        "lease_duration": lease_duration,
        "cases": resolved_cases,
    }
    return _attach_lane_metadata(manifest, lane_info, resolved_cases)


def validate_ci_config(config_path: Path, repo_root: Path) -> dict[str, object]:
    """Validate the full ci-config.json file and return resolved board manifests."""
    try:
        raw_data = json.loads(config_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        _fail(f"failed to read config {config_path}: {exc}")
    if not isinstance(raw_data, dict):
        _fail("ci-config.json root must be a JSON object")
    if raw_data.get("schema_version") != 1:
        _fail(f"unsupported schema_version: {raw_data.get('schema_version')!r}")

    try:
        harness_commit = eil_pin.read_eil_harness_commit(repo_root)
    except ValueError as exc:
        _fail(str(exc))
    emu_cfg = _validate_emulator_section(
        raw_data.get("emulator"), harness_commit=harness_commit
    )

    hil_section = raw_data.get("hil")
    if not isinstance(hil_section, dict):
        _fail("'hil' must be an object")
    missing_boards = [b for b in SUPPORTED_BOARDS if b not in hil_section]
    if missing_boards:
        _fail(f"missing hil board configs: {', '.join(missing_boards)}")
    extra_boards = [b for b in hil_section if b not in SUPPORTED_BOARDS]
    if extra_boards:
        _fail(f"unknown hil board configs: {', '.join(extra_boards)}")

    boards: dict[str, dict[str, object]] = {}
    global_keys: dict[str, tuple[str, str]] = {}
    for board in SUPPORTED_BOARDS:
        manifest = resolve_board_hil_lane(raw_data, board, repo_root)
        cases = manifest["cases"]
        if not isinstance(cases, list):
            _fail(f"hil.{board}: invalid resolved cases")
        for case in cases:
            key = str(case["artifact_key"])
            cid = str(case["id"])
            if key in global_keys:
                prev_board, prev_id = global_keys[key]
                _fail(
                    f"duplicate artifact_key '{key}' across "
                    f"{prev_board}:{prev_id} and {board}:{cid}"
                )
            global_keys[key] = (board, cid)
        boards[board] = manifest

    return {
        "schema_version": 1,
        "emulator": emu_cfg,
        "hil": boards,
    }


def resolve_emulator_config(  # noqa: PLR0913
    config_path: Path,
    repo_root: Path,
    *,
    commit_override: str | None = None,
    force_recompile_override: str | bool | None = None,
    cache_url_override: str | None = None,
    eil_engine_override: str | None = None,
) -> dict[str, object]:
    """Resolve effective emulator settings after applying overrides."""
    validated = validate_ci_config(config_path, repo_root)
    raw_emu = validated["emulator"]
    if not isinstance(raw_emu, dict):
        _fail("invalid emulator config")
    emu = dict(raw_emu)
    pinned_commit = str(emu["commit"])
    pin_source = str(emu.get("pin_source", "ci_config"))

    if commit_override is not None and commit_override != "":
        if commit_override.strip().lower() == "submodule":
            emu["commit"] = pinned_commit
        elif not COMMIT_SHA_RE.match(commit_override.strip()):
            _fail(f"invalid emulator commit override: {commit_override!r}")
        else:
            emu["commit"] = commit_override.strip().lower()
            pin_source = "override"

    if force_recompile_override is not None and force_recompile_override != "":
        emu["force_recompile"] = _parse_bool(force_recompile_override, field="force_recompile")

    if cache_url_override is not None and cache_url_override != "":
        emu["cache_url"] = _validate_cache_url(cache_url_override, field="cache_url override")

    if eil_engine_override is not None and eil_engine_override != "":
        try:
            emu["eil_engine"] = eil_pin.validate_eil_engine(
                eil_engine_override.strip(), field="eil_engine override"
            )
        except ValueError as exc:
            _fail(str(exc))

    target_commit = str(emu["commit"])
    return {
        "commit": target_commit,
        "custom_commit": target_commit != pinned_commit,
        "pinned_commit": pinned_commit,
        "pin_source": pin_source,
        "eil_harness_commit": emu.get("eil_harness_commit"),
        "eil_engine": str(emu.get("eil_engine", "legacy")),
        "force_recompile": bool(emu["force_recompile"]),
        "cache_url": str(emu["cache_url"]),
    }


def main(argv: list[str] | None = None) -> int:
    """CLI entrypoint for ci-config validation and resolution."""
    default_root = Path(__file__).resolve().parent.parent
    default_cfg = Path(__file__).resolve().parent / "ci-config.json"

    parser = argparse.ArgumentParser(description="Validate and resolve ci/ci-config.json")
    parser.add_argument("--config", type=Path, default=default_cfg)
    parser.add_argument("--repo-root", type=Path, default=default_root)
    parser.add_argument("--lanes-config", type=Path, default=None)
    sub = parser.add_subparsers(dest="command")
    sub.add_parser("validate", help="Validate ci-config.json (default)")

    emu_p = sub.add_parser("resolve-emulator", help="Resolve effective emulator settings")
    emu_p.add_argument("--commit", default=None)
    emu_p.add_argument("--force-recompile", default=None)
    emu_p.add_argument("--cache-url", default=None)
    emu_p.add_argument("--eil-engine", default=None)

    hil_p = sub.add_parser("resolve-hil", help="Resolve HIL manifest JSON for a board")
    hil_p.add_argument("--board", required=True, choices=SUPPORTED_BOARDS)
    hil_p.add_argument("--lane", default=None)

    args = parser.parse_args(argv)
    try:
        if args.command == "resolve-emulator":
            res = resolve_emulator_config(
                args.config,
                args.repo_root,
                commit_override=args.commit,
                force_recompile_override=args.force_recompile,
                cache_url_override=args.cache_url,
                eil_engine_override=args.eil_engine,
            )
            print(json.dumps(res, indent=2))
            return 0
        if args.command == "resolve-hil":
            raw_cfg = json.loads(args.config.read_text(encoding="utf-8"))
            if not isinstance(raw_cfg, dict):
                _fail("ci-config.json root must be a JSON object")
            manifest = resolve_board_hil_lane(
                raw_cfg,
                args.board,
                args.repo_root,
                lane=args.lane,
                lanes_config=args.lanes_config,
            )
            print(json.dumps(manifest, indent=2))
            return 0

        validated = validate_ci_config(args.config, args.repo_root)
        hil_map = validated["hil"]
        if not isinstance(hil_map, dict):
            _fail("invalid hil manifest")
        summary = {board: len(manifest["cases"]) for board, manifest in hil_map.items()}
    except ConfigError as exc:
        print(f"ci-config error: {exc}", file=sys.stderr)
        return 1
    else:
        print(f"ci-config valid: {summary}")
        return 0


if __name__ == "__main__":
    sys.exit(main())
