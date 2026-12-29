# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Shared ngspice discovery, batch runner, and measurement parser (RA8FW-2088)."""

from __future__ import annotations

import os
import re
import shutil
import subprocess
from pathlib import Path

OUT_DIR = Path(__file__).resolve().parent / "out"

WINDOWS_CANDIDATES = (
    Path(r"C:\Spice64\bin\ngspice_con.exe"),
    Path(r"C:\Spice64\bin\ngspice.exe"),
    Path(r"C:\Program Files\Spice64\bin\ngspice_con.exe"),
    Path(r"C:\Program Files\Spice64\bin\ngspice.exe"),
)

_MEAS_RE = re.compile(
    r"^\s*([a-zA-Z_][a-zA-Z0-9_]*)\s*=\s*([-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?)",
    re.MULTILINE,
)


def find_ngspice() -> str:
    """Locate a runnable ngspice CLI executable across POSIX and Windows."""
    env_bin = os.environ.get("NGSPICE_BIN")
    if env_bin:
        candidate = Path(env_bin)
        if candidate.is_file():
            return str(candidate)
        resolved = shutil.which(env_bin)
        if resolved:
            return resolved
        msg = f"NGSPICE_BIN={env_bin!r} does not exist"
        raise FileNotFoundError(msg)

    for name in ("ngspice_con.exe", "ngspice_con", "ngspice.exe", "ngspice"):
        resolved = shutil.which(name)
        if resolved:
            return resolved

    if os.name == "nt":
        for candidate in WINDOWS_CANDIDATES:
            if candidate.is_file():
                return str(candidate)

    msg = "Could not locate ngspice on PATH; install ngspice or set NGSPICE_BIN."
    raise FileNotFoundError(msg)


def run_ngspice(
    ngspice_bin: str,
    cir_name: str,
    netlist: str,
    *,
    out_dir: Path = OUT_DIR,
    timeout: int = 90,
) -> dict[str, float]:
    """Write a SPICE netlist, run ngspice in batch mode, and parse .meas scalars."""
    out_dir.mkdir(parents=True, exist_ok=True)
    cir_path = out_dir / cir_name
    log_path = out_dir / f"{Path(cir_name).stem}.log"
    cir_path.write_text(netlist.strip() + "\n", encoding="ascii")

    proc = subprocess.run(  # noqa: S603 -- validated ngspice binary path
        [ngspice_bin, "-b", str(cir_path)],
        cwd=out_dir.parent,
        capture_output=True,
        text=True,
        timeout=timeout,
        check=False,
    )
    combined = proc.stdout + ("\n" + proc.stderr if proc.stderr else "")
    log_path.write_text(combined, encoding="utf-8")

    low = combined.lower()
    if proc.returncode != 0 or "fatal" in low or "simulation interrupted" in low:
        msg = f"ngspice failed on {cir_name} (rc={proc.returncode}):\n{combined[-1200:]}"
        raise RuntimeError(msg)

    return {m.group(1).lower(): float(m.group(2)) for m in _MEAS_RE.finditer(combined)}


def require_range(
    checks: list[dict[str, object]],
    name: str,
    value: float,
    bounds: tuple[float, float],
    unit: str,
) -> None:
    """Record a bounded scalar verification check."""
    lo, hi = bounds
    checks.append(
        {
            "name": name,
            "value": round(value, 6),
            "min": lo,
            "max": hi,
            "unit": unit,
            "passed": lo <= value <= hi,
        }
    )
