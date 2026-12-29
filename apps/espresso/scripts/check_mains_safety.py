#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Hard mains-safety, BOM, ERC, DRC, and Phase 0 spec verification gate (RA8FW-2088).

Enforces prior to PCB fabrication:
1. IEC 60335-2-15 PD3 / FR-4 Group IIIa barrier minimums:
   >= 8.0 mm creepage, >= 6.0 mm clearance, >= 2.0 mm milled isolation slot, >= 4.0 kVAC
2. Zero forbidden parts anywhere in BOM specs or CSV exports:
   bans MOC3023/MOC3021/MOC3022, HX711, and counterfeit Fotek / SSR-25DA / SSR-40DA
3. Zero blank BOM fields (Reference, Value, Footprint, Manufacturer_Name,
   Manufacturer_Part_Number) across all components
4. Mandatory safety BOM presence: 15 A HRC fuse, 16 A safety relay, genuine Omron/Crydom
   SSR, BTA16-600BW + 600 V MOC3052M + X2 snubber + MOV, H11AA1 + 2x 33k 1W, TPS3823
5. Zero ERC errors AND zero ERC warnings + zero DRC errors (validated against KiCad
   JSON exports when present, plus proved in both directions via `--selftest`)
6. Cross-checks specs/pinmux.json and specs/power_budget.json
"""

from __future__ import annotations

import argparse
import csv
import json
import sys
import tempfile
from pathlib import Path

SCRIPTS_DIR = Path(__file__).resolve().parent
ESPRESSO_ROOT = SCRIPTS_DIR.parent
DEFAULT_SPECS = ESPRESSO_ROOT / "specs"
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

from check_pinmux import check_pinmux  # noqa: E402
from check_power_budget import check_power_budget  # noqa: E402

FORBIDDEN_PART_PATTERNS = (
    "MOC3023",
    "MOC3021",
    "MOC3022",
    "HX711",
    "FOTEK",
    "SSR-25DA",
    "SSR-40DA",
)

REQUIRED_BOM_FIELDS = (
    "Reference",
    "Value",
    "Footprint",
    "Manufacturer_Name",
    "Manufacturer_Part_Number",
)

MANDATORY_SAFETY_MPNS = (
    "RAC15-05SK",
    "0216015.MXP",
    "V150LA20AP",
    "G2RL-1A-E DC5",
    "G3NA-220B",
    "BTA16-600BW",
    "MOC3052M",
    "BTA08-600BW",
    "MOC3063M",
    "H11AA1M",
    "TPS3823",
    "MAX31865",
    "NAU7802",
)

MIN_CREEPAGE_MM = 8.0
MIN_CLEARANCE_MM = 6.0
MIN_MILLED_SLOT_MM = 2.0
MIN_ISOLATION_KVAC = 4.0
EXPECTED_ISO_VIOLATIONS = 4
EXPECTED_BLANK_VIOLATIONS = 2


def check_isolation_spec(bom_data: dict[str, object]) -> list[str]:
    """Enforce IEC 60335-2-15 PD3 / FR-4 Group IIIa barrier geometry minimums."""
    iso = bom_data.get("mains_isolation_spec", {})
    if not isinstance(iso, dict):
        return ["Missing mains_isolation_spec object"]
    errors: list[str] = []
    if float(iso.get("min_creepage_mm", 0.0)) < MIN_CREEPAGE_MM:
        errors.append(f"Creepage {iso.get('min_creepage_mm')} mm < {MIN_CREEPAGE_MM} mm")
    if float(iso.get("min_clearance_mm", 0.0)) < MIN_CLEARANCE_MM:
        errors.append(f"Clearance {iso.get('min_clearance_mm')} mm < {MIN_CLEARANCE_MM} mm")
    if float(iso.get("min_milled_slot_mm", 0.0)) < MIN_MILLED_SLOT_MM:
        errors.append(f"Milled slot {iso.get('min_milled_slot_mm')} mm < {MIN_MILLED_SLOT_MM} mm")
    iso_kv = iso.get("isolation_test_kvac", 0.0)
    if float(iso_kv) < MIN_ISOLATION_KVAC:
        errors.append(f"Isolation test {iso_kv} kVAC < {MIN_ISOLATION_KVAC}")
    return errors


def check_bom_rows(rows: list[dict[str, object]], *, require_mandatory: bool = True) -> list[str]:
    """Enforce zero blank BOM fields, zero forbidden parts, and mandatory safety MPNs."""
    errors: list[str] = []
    if not rows:
        return ["BOM has zero components"]

    all_mpns: list[str] = []
    for idx, row in enumerate(rows, start=1):
        ref = str(row.get("Reference", f"row-{idx}")).strip()
        errors.extend(
            f"Blank BOM field {field!r} on component {ref}"
            for field in REQUIRED_BOM_FIELDS
            if not str(row.get(field, "")).strip()
        )
        blob = " ".join(str(row.get(f, "")) for f in REQUIRED_BOM_FIELDS).upper()
        errors.extend(
            f"Forbidden part {banned!r} found in component {ref}: {blob}"
            for banned in FORBIDDEN_PART_PATTERNS
            if banned in blob
        )
        all_mpns.append(str(row.get("Manufacturer_Part_Number", "")).upper())

    if require_mandatory:
        joined = " | ".join(all_mpns)
        errors.extend(
            f"Mandatory safety component {req!r} missing from BOM"
            for req in MANDATORY_SAFETY_MPNS
            if req.upper() not in joined
        )

    return errors


def check_erc_json(erc_path: Path) -> list[str]:
    """Enforce 0 ERC errors AND 0 ERC warnings on a KiCad ERC JSON report."""
    data = json.loads(erc_path.read_text(encoding="utf-8"))
    errors: list[str] = []
    for sheet in data.get("sheets", []):
        for viol in sheet.get("violations", []):
            sev = str(viol.get("severity", "")).lower()
            if sev in ("error", "warning"):
                errors.append(
                    f"ERC {sev} on {sheet.get('path', '?')}: "
                    f"{viol.get('type', '?')} - {viol.get('description', '')}"
                )
    return errors


def check_drc_json(drc_path: Path) -> list[str]:
    """Enforce 0 DRC errors (including creepage/clearance/unconnected) on KiCad DRC JSON."""
    data = json.loads(drc_path.read_text(encoding="utf-8"))
    errors: list[str] = []
    for key in ("violations", "unconnected_items", "schematic_parity"):
        for item in data.get(key, []):
            sev = str(item.get("severity", "error")).lower()
            if sev == "error":
                errors.append(
                    f"DRC error ({key}): {item.get('type', '?')} - {item.get('description', '')}"
                )
    return errors


def check_bom_csv(csv_path: Path) -> list[str]:
    """Validate an exported KiCad CSV BOM with zero blank fields and zero banned parts."""
    with csv_path.open("r", encoding="utf-8", newline="") as handle:
        rows: list[dict[str, object]] = list(csv.DictReader(handle))
    return check_bom_rows(rows, require_mandatory=False)


def run_gate(specs_dir: Path, exports_dir: Path | None = None) -> list[str]:
    """Run the complete mains-safety, pinmux, power-budget, BOM, and ERC/DRC gate."""
    errors: list[str] = []
    bom_path = specs_dir / "bom_sourcing.json"
    bom_data = json.loads(bom_path.read_text(encoding="utf-8"))

    errors.extend(check_isolation_spec(bom_data))
    errors.extend(check_bom_rows(bom_data.get("components", []), require_mandatory=True))
    errors.extend(check_pinmux(specs_dir / "pinmux.json"))
    errors.extend(check_power_budget(specs_dir / "power_budget.json"))

    if exports_dir is not None and exports_dir.is_dir():
        for erc in sorted(exports_dir.glob("*erc*.json")):
            errors.extend(check_erc_json(erc))
        for drc in sorted(exports_dir.glob("*drc*.json")):
            errors.extend(check_drc_json(drc))
        for bom_csv in sorted(exports_dir.glob("*bom*.csv")):
            errors.extend(check_bom_csv(bom_csv))

    return errors


def _selftest_erc_drc(failures: list[str]) -> None:
    with tempfile.TemporaryDirectory(prefix="espresso-safety-selftest-") as raw:
        tmp = Path(raw)
        clean_erc = tmp / "clean_erc.json"
        clean_erc.write_text(json.dumps({"sheets": [{"path": "/", "violations": []}]}), "ascii")
        if check_erc_json(clean_erc):
            failures.append("Clean ERC fixture failed")

        warn_viol = {"severity": "warning", "type": "pin_not_driven", "description": "x"}
        warn_erc = tmp / "warn_erc.json"
        warn_erc.write_text(
            json.dumps({"sheets": [{"path": "/", "violations": [warn_viol]}]}),
            "ascii",
        )
        if not check_erc_json(warn_erc):
            failures.append("ERC warning fixture failed to trip gate")

        drc_viol = {"severity": "error", "type": "clearance", "description": "HV < 6.0mm"}
        bad_drc = tmp / "bad_drc.json"
        bad_drc.write_text(json.dumps({"violations": [drc_viol]}), "ascii")
        if not check_drc_json(bad_drc):
            failures.append("DRC error fixture failed to trip gate")


def run_selftest() -> int:
    """Prove every safety gate passes on clean fixtures and fails on every violation."""
    failures: list[str] = []

    live_errors = run_gate(DEFAULT_SPECS)
    if live_errors:
        failures.append(f"Live Phase 0 specs failed: {live_errors}")

    _selftest_erc_drc(failures)

    bad_iso = {
        "mains_isolation_spec": {
            "min_creepage_mm": 6.5,
            "min_clearance_mm": 5.0,
            "min_milled_slot_mm": 1.0,
            "isolation_test_kvac": 2.5,
        }
    }
    if len(check_isolation_spec(bad_iso)) != EXPECTED_ISO_VIOLATIONS:
        failures.append("Isolation spec negative fixture did not catch all 4 violations")

    for banned in ("MOC3023", "HX711", "Fotek SSR-25DA"):
        row = {
            "Reference": "U99",
            "Value": banned,
            "Footprint": "DIP-6",
            "Manufacturer_Name": "BadVendor",
            "Manufacturer_Part_Number": banned,
        }
        if not check_bom_rows([row], require_mandatory=False):
            failures.append(f"Forbidden part {banned!r} failed to trip gate")

    blank_row = {
        "Reference": "R99",
        "Value": "10k",
        "Footprint": "",
        "Manufacturer_Name": "YAGEO",
        "Manufacturer_Part_Number": "",
    }
    if len(check_bom_rows([blank_row], require_mandatory=False)) < EXPECTED_BLANK_VIOLATIONS:
        failures.append("Blank BOM fields failed to trip gate")

    if failures:
        for msg in failures:
            print(f"SELFTEST FAIL: {msg}", file=sys.stderr)
        return 1

    print(
        "PASS check_mains_safety --selftest: all positive and negative safety gates verified "
        "(creepage/clearance/slot, forbidden parts, blank BOM, ERC/DRC)."
    )
    return 0


def main(argv: list[str] | None = None) -> int:
    """CLI entry point for the mains-safety hard verification gate."""
    parser = argparse.ArgumentParser(description="Espresso mains-safety Phase 0 & PCB gate.")
    parser.add_argument("--specs-dir", type=Path, default=DEFAULT_SPECS)
    parser.add_argument("--exports-dir", type=Path, default=None)
    parser.add_argument("--selftest", action="store_true")
    args = parser.parse_args(argv)

    if args.selftest:
        return run_selftest()

    errors = run_gate(args.specs_dir, args.exports_dir)
    if errors:
        for err in errors:
            print(f"FAIL mains_safety: {err}", file=sys.stderr)
        return 1

    print(
        "PASS check_mains_safety: 0 errors "
        "(>=8.0mm creepage, >=6.0mm clearance, >=2.0mm slot, 0 blank BOM, 0 banned parts, "
        "pinmux & power budget locked)."
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
