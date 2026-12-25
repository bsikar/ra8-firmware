#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""RFC 0002 Phase 1 inline shadow parity comparator and promotion gate."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import Any, NoReturn

DEFAULT_MAX_WALL_RATIO = 0.85
DEFAULT_MIN_BIN_WALL_MS = 1000
DEFAULT_PROMOTION_STREAK = 10
MAX_HISTORY_ENTRIES = 100
_VALID_VERDICTS = frozenset({"PASS", "FAIL", "SKIP", "TIMEOUT", "CRASH", "FLAKE"})


class ParityError(ValueError):
    """Raised when a verdict report payload is malformed."""


def _fail(msg: str) -> NoReturn:
    raise ParityError(msg)


def _normalize_verdict(raw: object) -> str:
    val = str(raw or "").strip().upper()
    if val not in _VALID_VERDICTS:
        _fail(f"unsupported verdict: {raw!r}")
    return val


def _index_cases(report: dict[str, Any], *, label: str) -> dict[str, dict[str, Any]]:
    raw_cases = report.get("cases")
    if not isinstance(raw_cases, list):
        _fail(f"{label}: 'cases' must be a JSON list")
    indexed: dict[str, dict[str, Any]] = {}
    for idx, entry in enumerate(raw_cases):
        if not isinstance(entry, dict):
            _fail(f"{label}: cases[{idx}] must be an object")
        key = str(entry.get("app") or entry.get("id") or "").strip()
        if not key:
            _fail(f"{label}: cases[{idx}] missing 'app' or 'id'")
        if key in indexed:
            _fail(f"{label}: duplicate case key '{key}'")
        indexed[key] = {
            "app": key,
            "id": str(entry.get("id") or key),
            "board": str(entry.get("board") or ""),
            "verdict": _normalize_verdict(entry.get("verdict")),
            "failure_class": str(entry.get("failure_class") or ""),
            "detail": str(entry.get("detail") or ""),
            "elf_sha256": str(entry.get("elf_sha256") or "").lower(),
            "frame_sha256": str(entry.get("frame_sha256") or "").lower(),
        }
    return indexed


def _is_failure_verdict(verdict: str) -> bool:
    return verdict in ("FAIL", "TIMEOUT", "CRASH", "FLAKE")


def _diff_shared_cases(
    shared: list[str],
    bin_cases: dict[str, dict[str, Any]],
    lib_cases: dict[str, dict[str, Any]],
) -> dict[str, list[Any]]:
    verdict_diffs: list[dict[str, Any]] = []
    elf_sha_diffs: list[dict[str, Any]] = []
    frame_sha_diffs: list[dict[str, Any]] = []
    matched_negative_faults: list[str] = []
    flake_cases: list[str] = []

    for app in shared:
        bc = bin_cases[app]
        lc = lib_cases[app]
        if lc["verdict"] == "FLAKE":
            flake_cases.append(app)
        if bc["verdict"] != lc["verdict"]:
            verdict_diffs.append(
                {
                    "app": app,
                    "bin_verdict": bc["verdict"],
                    "lib_verdict": lc["verdict"],
                    "bin_detail": bc["detail"],
                    "lib_detail": lc["detail"],
                }
            )
        elif _is_failure_verdict(bc["verdict"]):
            matched_negative_faults.append(app)
        if bc["elf_sha256"] and lc["elf_sha256"] and bc["elf_sha256"] != lc["elf_sha256"]:
            elf_sha_diffs.append(
                {
                    "app": app,
                    "bin_elf_sha256": bc["elf_sha256"],
                    "lib_elf_sha256": lc["elf_sha256"],
                }
            )
        if bc["frame_sha256"] and lc["frame_sha256"] and bc["frame_sha256"] != lc["frame_sha256"]:
            frame_sha_diffs.append(
                {
                    "app": app,
                    "bin_frame_sha256": bc["frame_sha256"],
                    "lib_frame_sha256": lc["frame_sha256"],
                }
            )
    return {
        "verdict_diffs": verdict_diffs,
        "elf_sha_diffs": elf_sha_diffs,
        "frame_sha_diffs": frame_sha_diffs,
        "matched_negative_faults": matched_negative_faults,
        "flake_cases": flake_cases,
    }


def _check_reruns(
    shared: list[str],
    lib_cases: dict[str, dict[str, Any]],
    rerun_reports: list[dict[str, Any]] | None,
) -> list[dict[str, Any]]:
    rerun_diffs: list[dict[str, Any]] = []
    for run_idx, rpt in enumerate(rerun_reports or (), start=1):
        rcases = _index_cases(rpt, label=f"rerun-{run_idx}")
        if set(rcases) != set(lib_cases):
            rerun_diffs.append(
                {
                    "rerun": run_idx,
                    "reason": "inventory_mismatch",
                    "missing": sorted(set(lib_cases) - set(rcases)),
                    "extra": sorted(set(rcases) - set(lib_cases)),
                }
            )
            continue
        rerun_diffs.extend(
            {
                "rerun": run_idx,
                "app": app,
                "baseline_verdict": lib_cases[app]["verdict"],
                "rerun_verdict": rcases[app]["verdict"],
            }
            for app in shared
            if rcases[app]["verdict"] != lib_cases[app]["verdict"]
        )
    return rerun_diffs


def compare_reports(  # noqa: PLR0913
    bin_report: dict[str, Any],
    lib_report: dict[str, Any],
    *,
    max_wall_ratio: float = DEFAULT_MAX_WALL_RATIO,
    min_bin_wall_ms_for_ratio: int = DEFAULT_MIN_BIN_WALL_MS,
    require_negative_fault: bool = False,
    rerun_reports: list[dict[str, Any]] | None = None,
) -> dict[str, Any]:
    """Compare binary-EIL and lib-EIL reports and return a structured parity verdict."""
    bin_cases = _index_cases(bin_report, label="bin-verdicts")
    lib_cases = _index_cases(lib_report, label="lib-verdicts")

    missing_in_lib = sorted(set(bin_cases) - set(lib_cases))
    extra_in_lib = sorted(set(lib_cases) - set(bin_cases))
    shared = sorted(set(bin_cases) & set(lib_cases))

    case_diffs = _diff_shared_cases(shared, bin_cases, lib_cases)
    rerun_diffs = _check_reruns(shared, lib_cases, rerun_reports)

    bin_wall_ms = int(bin_report.get("wall_ms") or 0)
    lib_wall_ms = int(lib_report.get("wall_ms") or 0)
    wall_ratio = (lib_wall_ms / bin_wall_ms) if bin_wall_ms > 0 else 0.0
    wall_ratio_checked = bin_wall_ms >= min_bin_wall_ms_for_ratio
    wall_ratio_ok = (not wall_ratio_checked) or (wall_ratio <= max_wall_ratio)

    counts = lib_report.get("counts")
    reported_flakes = int(counts.get("flakes") or 0) if isinstance(counts, dict) else 0
    zero_flakes_ok = reported_flakes == 0 and not case_diffs["flake_cases"] and not rerun_diffs

    inventory_ok = (not missing_in_lib) and (not extra_in_lib) and (len(shared) > 0)
    verdicts_ok = not case_diffs["verdict_diffs"]
    hashes_ok = (not case_diffs["elf_sha_diffs"]) and (not case_diffs["frame_sha_diffs"])
    negative_fault_ok = (not require_negative_fault) or (
        len(case_diffs["matched_negative_faults"]) >= 1
    )

    ok = (
        inventory_ok
        and verdicts_ok
        and hashes_ok
        and zero_flakes_ok
        and wall_ratio_ok
        and negative_fault_ok
    )
    return {
        "schema_version": 1,
        "ok": ok,
        "gates": {
            "inventory_ok": inventory_ok,
            "verdicts_ok": verdicts_ok,
            "hashes_ok": hashes_ok,
            "zero_flakes_ok": zero_flakes_ok,
            "wall_ratio_ok": wall_ratio_ok,
            "negative_fault_ok": negative_fault_ok,
        },
        "summary": {
            "bin_cases": len(bin_cases),
            "lib_cases": len(lib_cases),
            "shared_cases": len(shared),
            "matched_negative_faults": len(case_diffs["matched_negative_faults"]),
            "bin_wall_ms": bin_wall_ms,
            "lib_wall_ms": lib_wall_ms,
            "wall_ratio": round(wall_ratio, 4),
            "max_wall_ratio": max_wall_ratio,
            "wall_ratio_checked": wall_ratio_checked,
            "reruns_checked": len(rerun_reports or ()),
        },
        "diffs": {
            "missing_in_lib": missing_in_lib,
            "extra_in_lib": extra_in_lib,
            "verdict_diffs": case_diffs["verdict_diffs"],
            "elf_sha_diffs": case_diffs["elf_sha_diffs"],
            "frame_sha_diffs": case_diffs["frame_sha_diffs"],
            "flake_cases": case_diffs["flake_cases"],
            "rerun_diffs": rerun_diffs,
        },
    }


def update_streak(
    history_path: Path,
    *,
    run_id: str,
    sha: str,
    parity_ok: bool,
    required_streak: int = DEFAULT_PROMOTION_STREAK,
) -> dict[str, Any]:
    """Append a parity run outcome and compute consecutive-green promotion readiness."""
    history: list[dict[str, Any]] = []
    if history_path.is_file():
        raw = json.loads(history_path.read_text(encoding="utf-8"))
        if isinstance(raw, dict) and isinstance(raw.get("runs"), list):
            history = list(raw["runs"])

    history.append({"run_id": run_id, "sha": sha, "ok": bool(parity_ok)})
    history = history[-MAX_HISTORY_ENTRIES:]

    streak = 0
    for item in reversed(history):
        if item.get("ok") is True:
            streak += 1
        else:
            break

    state = {
        "schema_version": 1,
        "required_streak": required_streak,
        "consecutive_green": streak,
        "promotion_ready": streak >= required_streak,
        "runs": history,
    }
    history_path.parent.mkdir(parents=True, exist_ok=True)
    history_path.write_text(json.dumps(state, indent=2) + "\n", encoding="utf-8")
    return state


def render_markdown(report: dict[str, Any], streak: dict[str, Any] | None = None) -> str:
    """Render a compact Markdown summary suitable for $GITHUB_STEP_SUMMARY."""
    s = report["summary"]
    g = report["gates"]
    status = "PASS" if report["ok"] else "FAIL"
    lines = [
        f"### EIL Shadow Parity ({status})",
        "",
        "| Gate | Status | Detail |",
        "|---|---|---|",
        f"| Inventory | {'PASS' if g['inventory_ok'] else 'FAIL'} | "
        f"bin={s['bin_cases']} lib={s['lib_cases']} shared={s['shared_cases']} |",
        f"| Verdicts | {'PASS' if g['verdicts_ok'] else 'FAIL'} | "
        f"diffs={len(report['diffs']['verdict_diffs'])} "
        f"neg_faults={s['matched_negative_faults']} |",
        f"| ELF/Frame SHA-256 | {'PASS' if g['hashes_ok'] else 'FAIL'} | "
        f"elf_diffs={len(report['diffs']['elf_sha_diffs'])} "
        f"frame_diffs={len(report['diffs']['frame_sha_diffs'])} |",
        f"| Zero-Flake | {'PASS' if g['zero_flakes_ok'] else 'FAIL'} | "
        f"flakes={len(report['diffs']['flake_cases'])} "
        f"reruns={s['reruns_checked']} |",
        f"| Wall Speedup | {'PASS' if g['wall_ratio_ok'] else 'FAIL'} | "
        f"lib={s['lib_wall_ms']}ms / bin={s['bin_wall_ms']}ms "
        f"(ratio={s['wall_ratio']:.2f}x <= {s['max_wall_ratio']:.2f}x) |",
    ]
    if streak is not None:
        ready = "YES" if streak["promotion_ready"] else "NO"
        lines.append(
            f"| Promotion Streak | {streak['consecutive_green']}/{streak['required_streak']} "
            f"| ready={ready} |"
        )
    return "\n".join(lines) + "\n"


def _run_selftest() -> int:
    base_bin = {
        "wall_ms": 10000,
        "cases": [
            {"app": "blink", "verdict": "PASS", "elf_sha256": "a" * 64},
            {"app": "fault_neg", "verdict": "FAIL", "elf_sha256": "b" * 64},
        ],
    }
    base_lib = {
        "wall_ms": 7000,
        "counts": {"flakes": 0},
        "cases": [
            {"app": "blink", "verdict": "PASS", "elf_sha256": "a" * 64},
            {"app": "fault_neg", "verdict": "FAIL", "elf_sha256": "b" * 64},
        ],
    }
    ok_res = compare_reports(base_bin, base_lib, require_negative_fault=True)
    if not ok_res["ok"]:
        _fail(f"expected clean parity pass: {ok_res}")

    bad_lib = json.loads(json.dumps(base_lib))
    bad_lib["cases"][0]["verdict"] = "FAIL"
    bad_res = compare_reports(base_bin, bad_lib)
    if bad_res["ok"] or bad_res["gates"]["verdicts_ok"]:
        _fail("expected verdict mismatch to fail")

    slow_lib = json.loads(json.dumps(base_lib))
    slow_lib["wall_ms"] = 9500
    slow_res = compare_reports(base_bin, slow_lib)
    if slow_res["ok"] or slow_res["gates"]["wall_ratio_ok"]:
        _fail("expected wall ratio overrun to fail")

    print("eil_parity.py --selftest: PASS")
    return 0


def main(argv: list[str] | None = None) -> int:
    """CLI entrypoint for RFC 0002 EIL shadow parity evaluation."""
    parser = argparse.ArgumentParser(description="RFC 0002 EIL shadow parity evaluator")
    parser.add_argument("--selftest", action="store_true", help="Run built-in self-test")
    parser.add_argument("--bin", dest="bin_path", type=Path, help="Legacy bin-verdicts.json")
    parser.add_argument("--lib", dest="lib_path", type=Path, help="ra8_eil eil-report.json")
    parser.add_argument("--rerun", type=Path, action="append", default=[], help="Extra rerun JSON")
    parser.add_argument("--max-wall-ratio", type=float, default=DEFAULT_MAX_WALL_RATIO)
    parser.add_argument("--min-bin-wall-ms", type=int, default=DEFAULT_MIN_BIN_WALL_MS)
    parser.add_argument("--require-negative-fault", action="store_true")
    parser.add_argument("--out-json", type=Path, default=None)
    parser.add_argument("--summary-md", type=Path, default=None)
    parser.add_argument("--history", type=Path, default=None)
    parser.add_argument("--run-id", default="local")
    parser.add_argument("--sha", default="unknown")
    parser.add_argument("--required-streak", type=int, default=DEFAULT_PROMOTION_STREAK)
    parser.add_argument("--non-blocking", action="store_true")
    args = parser.parse_args(argv)

    if args.selftest:
        return _run_selftest()
    if args.bin_path is None or args.lib_path is None:
        parser.error("--bin and --lib are required unless --selftest is specified")

    bin_report = json.loads(args.bin_path.read_text(encoding="utf-8"))
    lib_report = json.loads(args.lib_path.read_text(encoding="utf-8"))
    reruns = [json.loads(p.read_text(encoding="utf-8")) for p in args.rerun]

    result = compare_reports(
        bin_report,
        lib_report,
        max_wall_ratio=args.max_wall_ratio,
        min_bin_wall_ms_for_ratio=args.min_bin_wall_ms,
        require_negative_fault=args.require_negative_fault,
        rerun_reports=reruns,
    )
    streak = None
    if args.history is not None:
        streak = update_streak(
            args.history,
            run_id=args.run_id,
            sha=args.sha,
            parity_ok=result["ok"],
            required_streak=args.required_streak,
        )
        result["streak"] = {
            "consecutive_green": streak["consecutive_green"],
            "required_streak": streak["required_streak"],
            "promotion_ready": streak["promotion_ready"],
        }

    if args.out_json is not None:
        args.out_json.parent.mkdir(parents=True, exist_ok=True)
        args.out_json.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")

    md = render_markdown(result, streak)
    if args.summary_md is not None:
        args.summary_md.parent.mkdir(parents=True, exist_ok=True)
        args.summary_md.write_text(md, encoding="utf-8")

    print(json.dumps(result, indent=2))
    return 0 if (result["ok"] or args.non_blocking) else 1


if __name__ == "__main__":
    sys.exit(main())
