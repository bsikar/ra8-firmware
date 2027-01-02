#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Adapt `ra8_verify manifest export-json` into board-scoped `hil-manifest.json`.

Allows `star-hil` physical bench runners on `main` (RFC 0002 Phase 2) to read
the single unified `manifest.json` produced from `<app>/verify.zon` without
breaking backwards compatibility with legacy `hil-manifest.json`.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from pathlib import Path
from typing import Any, NoReturn

_SUPPORTED_HIL_MODES = frozenset(
    {"jlink_memprobe", "uart_scrape", "rtt_scrape", "hil_eth_tcp", "c6_camera_livestream"}
)
_SLUG_RE = re.compile(r"[^A-Za-z0-9._-]+")
_MAX_KEY_SLUG_LEN = 160
_DEFAULT_BAUD = 115200


class AdapterError(ValueError):
    """Raised when a verify manifest cannot be adapted for star-hil."""


def _fail(msg: str) -> NoReturn:
    raise AdapterError(msg)


def is_verify_manifest(data: dict[str, Any]) -> bool:
    """Return True if JSON object is a `ra8_verify manifest export-json` document."""
    if not isinstance(data, dict) or "board" in data:
        return False
    cases = data.get("cases")
    if not isinstance(cases, list):
        return False
    if not cases:
        return data.get("schema_version") == 1
    first = cases[0]
    return isinstance(first, dict) and "shared" in first


def artifact_key_for_case(case_id: str) -> str:
    """Mirror ci/validate_ci_config.py canonical artifact key derivation."""
    slug = _SLUG_RE.sub("_", case_id).strip("_")
    digest = hashlib.sha256(case_id.encode("utf-8")).hexdigest()[:8]
    if len(slug) > _MAX_KEY_SLUG_LEN:
        slug = slug[:_MAX_KEY_SLUG_LEN].rstrip("_")
    return f"{slug}__{digest}"


def _convert_mode(raw_mode: str) -> str:
    return "hil_eth_tcp" if raw_mode == "eth_tcp" else raw_mode


def _populate_mode_fields(
    rec: dict[str, Any],
    mode: str,
    shared: dict[str, Any],
    uart_device: object,
    uart_baud: int,
) -> None:
    if mode == "jlink_memprobe":
        mp = shared.get("memprobe") or {}
        rec["symbol"] = str(mp.get("symbol") or "")
        rec["min_advance"] = int(mp.get("min_advance", 5))
        rec["seconds"] = int(mp.get("probe_seconds", 3))
        if mp.get("boot_s") is not None:
            rec["boot_s"] = int(mp["boot_s"])
        if mp.get("failure_symbol"):
            rec["failure_symbol"] = str(mp["failure_symbol"])
            rec["max_failure"] = int(mp.get("max_failure", 0))
    elif mode == "uart_scrape":
        rec["expect"] = str(shared.get("expect") or "")
        rec["timeout_s"] = int(shared.get("hil_timeout_s", 30))
        rec["uart_device"] = uart_device
        rec["uart_baud"] = uart_baud
        if shared.get("expect_short_ok"):
            rec["expect_short_ok"] = True
        if shared.get("expect_negative"):
            rec["expect_negative"] = list(shared["expect_negative"])
        if shared.get("expect_negative_regex"):
            rec["expect_negative_regex"] = str(shared["expect_negative_regex"])
    elif mode == "rtt_scrape":
        rtt = shared.get("rtt") or {}
        rec["expect"] = str(shared.get("expect") or "")
        rec["timeout_s"] = int(shared.get("hil_timeout_s", 30))
        if shared.get("expect_short_ok"):
            rec["expect_short_ok"] = True
        rec["rtt_buf_symbol"] = str(rtt.get("buf_symbol") or "_SEGGER_RTT")
        rec["rtt_buf_bytes"] = int(rtt.get("buf_bytes", 1024))
    elif mode == "hil_eth_tcp":
        eth = shared.get("eth_tcp") or {}
        rec["expect"] = str(shared.get("expect") or "")
        rec["timeout_s"] = int(shared.get("hil_timeout_s", 30))
        rec["port"] = int(eth.get("port", 8080))
        rec["proto"] = str(eth.get("proto") or "tcp")
    elif mode == "c6_camera_livestream":
        cam = shared.get("camera_livestream") or {}
        rec["timeout_s"] = int(shared.get("hil_timeout_s", 45))
        rec["width"] = int(cam.get("width", 320))
        rec["height"] = int(cam.get("height", 240))


def _adapt_case(
    entry: dict[str, Any],
    *,
    board: str,
    target_lane: str,
    uart_device: object,
    uart_baud: int,
) -> dict[str, Any] | None:
    if entry.get("board") != board or entry.get("excluded") is not None:
        return None
    shared = entry.get("shared")
    if not isinstance(shared, dict):
        return None
    lanes = shared.get("lanes") or []
    if target_lane not in lanes and board not in lanes:
        return None
    mode = _convert_mode(str(shared.get("mode") or ""))
    if mode not in _SUPPORTED_HIL_MODES:
        return None

    case_id = str(entry["id"])
    app_name = str(entry.get("app") or Path(case_id).name)
    elf_rel = str(entry.get("elf_rel") or f"zig-out/arm/{app_name}.elf")
    rec: dict[str, Any] = {
        "id": case_id,
        "artifact_key": artifact_key_for_case(case_id),
        "app_name": app_name,
        "elf": elf_rel,
        "mode": mode,
        "post_power_cycle_halt": bool(shared.get("post_power_cycle_halt", False)),
    }
    _populate_mode_fields(rec, mode, shared, uart_device, uart_baud)
    return rec


def adapt_verify_manifest(
    verify_data: dict[str, Any],
    *,
    board: str,
    lane: str | None = None,
    ci_config: dict[str, Any] | None = None,
) -> dict[str, Any]:
    """Convert a unified verify manifest into a board-scoped `hil-manifest.json`."""
    if not is_verify_manifest(verify_data):
        _fail("input JSON is not a ra8_verify manifest export-json document")

    board_cfg: dict[str, Any] = {}
    if isinstance(ci_config, dict):
        hil_map = ci_config.get("hil")
        if isinstance(hil_map, dict) and isinstance(hil_map.get(board), dict):
            board_cfg = hil_map[board]

    uart_device = board_cfg.get("uart_device")
    uart_baud = int(board_cfg.get("uart_baud", _DEFAULT_BAUD))
    lease_duration = str(board_cfg.get("lease_duration", "30m"))
    target_lane = lane or board

    resolved_cases: list[dict[str, Any]] = []
    for entry in verify_data.get("cases", []):
        if not isinstance(entry, dict):
            continue
        rec = _adapt_case(
            entry,
            board=board,
            target_lane=target_lane,
            uart_device=uart_device,
            uart_baud=uart_baud,
        )
        if rec is not None:
            resolved_cases.append(rec)

    resolved_cases.sort(key=lambda r: str(r["id"]))
    out: dict[str, Any] = {
        "schema_version": 1,
        "source_format": "verify_manifest",
        "board": board,
        "lane": target_lane,
        "uart_device": uart_device,
        "uart_baud": uart_baud,
        "lease_duration": lease_duration,
        "cases": resolved_cases,
    }
    recovery = next(
        (c for c in resolved_cases if c["app_name"] == "blink"),
        resolved_cases[0] if resolved_cases else None,
    )
    if recovery is not None:
        out["recovery_elf"] = f"{recovery['artifact_key']}.elf"
    return out


def main(argv: list[str] | None = None) -> int:
    """CLI entrypoint for adapting verify.zon manifest JSON for star-hil."""
    parser = argparse.ArgumentParser(description="Adapt verify manifest.json for star-hil")
    parser.add_argument("--manifest", type=Path, required=True)
    parser.add_argument("--board", required=True)
    parser.add_argument("--lane", default=None)
    parser.add_argument("--ci-config", type=Path, default=None)
    parser.add_argument("--out", type=Path, default=None)
    parser.add_argument("--detect-only", action="store_true")
    args = parser.parse_args(argv)

    data = json.loads(args.manifest.read_text(encoding="utf-8"))
    if args.detect_only:
        return 0 if is_verify_manifest(data) else 1

    ci_cfg = (
        json.loads(args.ci_config.read_text(encoding="utf-8"))
        if args.ci_config is not None and args.ci_config.is_file()
        else None
    )
    adapted = adapt_verify_manifest(data, board=args.board, lane=args.lane, ci_config=ci_cfg)
    payload = json.dumps(adapted, indent=2) + "\n"
    if args.out is not None:
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(payload, encoding="utf-8")
    else:
        sys.stdout.write(payload)
    return 0


if __name__ == "__main__":
    sys.exit(main())
