#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Cross-platform ngspice verification runner for the E24 espresso controller (RA8FW-2088).

Runs all four Phase 0 analog/mains SPICE verification benches:
  1. ac_zerocross     - H11AA1 120 V / 60 Hz zero-cross + 2x 33k 1W power & phase delay
  2. triac_snubber    - BTA16-600BW + 600 V MOC3052M + RC snubber + MOV dV/dt clamp
  3. safety_interlock - TPS3823 watchdog + 10k pull-downs cutting HV_EN < 200 ms
  4. sensors          - PT1000 MAX31865, 0.5-4.5V pressure divider/clamp, switch ESD/debounce

Usage:
    python3 apps/espresso/sim/run_all.py
    python3 apps/espresso/sim/run_all.py --list
    python3 apps/espresso/sim/run_all.py ac_zerocross sensors
"""

from __future__ import annotations

import argparse
import json
import sys
from collections.abc import Callable
from pathlib import Path

SIM_DIR = Path(__file__).resolve().parent
if str(SIM_DIR) not in sys.path:
    sys.path.insert(0, str(SIM_DIR))

from bench_ac_zerocross import run_bench as run_ac_zerocross  # noqa: E402
from bench_safety_interlock import run_bench as run_safety_interlock  # noqa: E402
from bench_sensors import run_bench as run_sensors  # noqa: E402
from bench_triac_snubber import run_bench as run_triac_snubber  # noqa: E402
from spice_harness import OUT_DIR, find_ngspice  # noqa: E402

BenchFn = Callable[[str | None, Path], dict[str, object]]

BENCHES: dict[str, BenchFn] = {
    "ac_zerocross": run_ac_zerocross,
    "triac_snubber": run_triac_snubber,
    "safety_interlock": run_safety_interlock,
    "sensors": run_sensors,
}


def main(argv: list[str] | None = None) -> int:
    """Discover ngspice, execute requested benches, write results.json, and gate exit code."""
    parser = argparse.ArgumentParser(
        description="Run all espresso hardware ngspice verification benches."
    )
    parser.add_argument("benches", nargs="*", help="Optional subset of bench names to run")
    parser.add_argument("--list", action="store_true", help="List available bench names and exit")
    parser.add_argument("--out-dir", type=Path, default=OUT_DIR, help="Output directory for logs")
    args = parser.parse_args(argv)

    if args.list:
        for name in BENCHES:
            print(name)
        return 0

    selected = args.benches or list(BENCHES.keys())
    unknown = [name for name in selected if name not in BENCHES]
    if unknown:
        print(f"Unknown bench(es): {unknown}. Valid: {list(BENCHES.keys())}", file=sys.stderr)
        return 2

    ngspice_bin = find_ngspice()
    results: list[dict[str, object]] = []
    all_passed = True

    for name in selected:
        res = BENCHES[name](ngspice_bin, args.out_dir)
        results.append(res)
        status = "PASS" if res["passed"] else "FAIL"
        n_checks = len(res["checks"]) if isinstance(res["checks"], list) else 0
        print(f"[{status}] {name} ({n_checks} checks)")
        if not res["passed"]:
            all_passed = False
            for chk in res["checks"]:  # type: ignore[union-attr]
                if not chk["passed"]:
                    print(
                        f"  FAIL {chk['name']}: {chk['value']} {chk['unit']} "
                        f"outside [{chk['min']}, {chk['max']}]",
                        file=sys.stderr,
                    )

    args.out_dir.mkdir(parents=True, exist_ok=True)
    summary = {"ngspice_bin": ngspice_bin, "all_passed": all_passed, "results": results}
    (args.out_dir / "results.json").write_text(
        json.dumps(summary, indent=2) + "\n", encoding="ascii"
    )
    return 0 if all_passed else 1


if __name__ == "__main__":
    sys.exit(main())
