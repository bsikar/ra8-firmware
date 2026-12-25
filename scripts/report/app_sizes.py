#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Per-app size visualizer for ra8-firmware.

Walks every examples/ek_ra8d2/<tier>/.../<app>/build/<app>.elf, runs
`arm-none-eabi-size --format=sysv` on it, parses the output, and
emits two markdown tables to stdout:

  1. A combined sortable summary table (one row per app) with
     text / data / bss / total columns, sorted by total size.
  2. A per-app section breakdown (only when --verbose is passed).

Optionally writes the rendered output to the ignored local report
``build/reports/APP_SIZES.md`` when ``--write`` is passed.  This report
describes only ELF files present in the current workspace, so it is not a
version-controlled source of truth.  Missing tools, missing ELFs, and an ELF
that cannot be inspected all fail closed.

Usage:

    python3 scripts/report/app_sizes.py
    python3 scripts/report/app_sizes.py --write
    python3 scripts/report/app_sizes.py --verbose

Copyright (c) 2026 Brighton Sikarskie
SPDX-License-Identifier: MIT
"""

from __future__ import annotations

import argparse
import os
import shutil
import subprocess
import sys
import tempfile
from dataclasses import dataclass, field
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
APPS_DIR = REPO_ROOT / "examples" / "ek_ra8d2"
DEFAULT_OUT = REPO_ROOT / "build" / "reports" / "APP_SIZES.md"
SIZE_TOOL = "arm-none-eabi-size"

# Section -> bucket. Anything matching .text* lands in "text", and
# so on. .debug_* / .ARM.attributes / .comment are dropped from the
# headline numbers because they do not consume on-target memory.
TEXT_PREFIXES = (
    ".text",
    ".vectors",
    ".rodata",
    ".init",
    ".fini",
    ".gnu.sgstubs",
    ".ARM.exidx",
    ".ARM.extab",
    ".init_array",
    ".fini_array",
    ".preinit_array",
)
DATA_PREFIXES = (".data", ".sdata", ".tdata")
BSS_PREFIXES = (".bss", ".sbss", ".tbss", ".stack_canary", ".heap", ".stack", ".noinit")
DROP_PREFIXES = (
    ".debug_",
    ".ARM.attributes",
    ".comment",
    ".symtab",
    ".strtab",
    ".shstrtab",
    ".option_setting_",
)


@dataclass
class AppSizes:
    """Aggregated size buckets for one application ELF."""

    name: str
    elf: Path
    text: int = 0
    data: int = 0
    bss: int = 0
    sections: list[tuple] = field(default_factory=list)

    @property
    def total(self) -> int:
        """Sum of text + data + bss in bytes (on-target footprint)."""
        return self.text + self.data + self.bss


def find_size_tool() -> str | None:
    """Locate arm-none-eabi-size, llvm-size, or size on PATH."""
    return shutil.which(SIZE_TOOL) or shutil.which("llvm-size") or shutil.which("size")


def collect_elfs(apps_dir: Path = APPS_DIR) -> list[Path]:
    """Every built app ELF currently on disk.

    Reports what HAS been built rather than what could be: an app that was
    never compiled is simply absent from the size table, not zero-sized.
    """
    out: list[Path] = []
    if not apps_dir.is_dir():
        return out
    root_resolved = apps_dir.resolve()
    for build_dir in sorted(apps_dir.rglob("build")):
        if build_dir.is_symlink() or not build_dir.is_dir():
            continue
        app_dir = build_dir.parent
        if app_dir == apps_dir:
            continue
        elf = build_dir / f"{app_dir.name}.elf"
        if elf.is_symlink() or not elf.is_file():
            continue
        try:
            elf.resolve(strict=True).relative_to(root_resolved)
        except (OSError, ValueError):
            continue
        out.append(elf)
    return out


def input_error(size_tool: str | None, elfs: list[Path]) -> str | None:
    """Describe a missing report prerequisite, or return ``None``."""
    if size_tool is None:
        return f"{SIZE_TOOL} not found on PATH"
    if not elfs:
        return (
            "no examples/ek_ra8d2/<tier>/.../<app>/build/<app>.elf found; "
            "build the desired applications first"
        )
    return None


def run_selftest() -> int:
    """Prove discovery, CRLF sysv parsing, symlink containment, and prerequisites."""
    failures: list[str] = []
    with tempfile.TemporaryDirectory() as tmp:
        Path(tmp).chmod(0o700)
        root = Path(tmp) / "examples" / "ek_ra8d2"
        expected = (
            root / "alpha" / "build" / "alpha.elf",
            root / "beta" / "build" / "beta.elf",
        )
        for elf in expected:
            elf.parent.mkdir(parents=True, exist_ok=True)
            elf.touch()

        unrelated = root / "beta" / "build" / "helper.elf"
        unrelated.touch()
        shallow = root / "build" / "ek_ra8d2.elf"
        shallow.parent.mkdir(parents=True, exist_ok=True)
        shallow.touch()

        found = collect_elfs(root)
        want = list(expected)
        if found != want:
            failures.append(
                f"expected {[str(p.relative_to(root)) for p in want]}, "
                f"found {[str(p.relative_to(root)) for p in found]}"
            )
        if input_error(None, found) != f"{SIZE_TOOL} not found on PATH":
            failures.append("missing tool was accepted")
        if input_error("/bin/size", []) is None:
            failures.append("empty ELF set was accepted")
        if input_error("/bin/size", found) is not None:
            failures.append("valid inputs were rejected")

        # Symlinked ELF pointing outside apps_dir must be excluded.
        outside_elf = Path(tmp) / "outside.elf"
        outside_elf.touch()
        sym_build = root / "escaped" / "build"
        sym_build.mkdir(parents=True, exist_ok=True)
        (sym_build / "escaped.elf").symlink_to(outside_elf)
        if collect_elfs(root) != want:
            failures.append("symlinked ELF escaped root")

        # CRLF sysv output bucketing check.
        sample_sysv = (
            "alpha.elf  :\r\n"
            "section       size   addr\r\n"
            ".text         1000   0x2000000\r\n"
            ".data           64   0x22000000\r\n"
            ".bss           256   0x22000040\r\n"
            ".debug_info   9999   0x0\r\n"
            "Total        11319\r\n"
        )
        parsed = parse_sysv_sizes(expected[0], sample_sysv, apps_dir=root)
        if (parsed.text, parsed.data, parsed.bss, parsed.total) != (1000, 64, 256, 1320):
            failures.append(f"CRLF sysv parse mismatch: {parsed}")

        # Atomic report writer must refuse a symlink destination.
        sym_out = Path(tmp) / "report_link.md"
        sym_out.symlink_to(Path(tmp) / "outside_target.md")
        try:
            write_report(sym_out, "# test\n")
            failures.append("write_report accepted a symlink destination")
        except OSError:
            pass
        reg_out = Path(tmp) / "reports" / "APP_SIZES.md"
        write_report(reg_out, "# ok\n")
        if reg_out.read_text(encoding="ascii") != "# ok\n":
            failures.append("write_report content mismatch")

    if failures:
        print("app_sizes.py --selftest: FAILED", file=sys.stderr)
        for msg in failures:
            print(f"  {msg}", file=sys.stderr)
        return 1
    print("app_sizes.py --selftest: PASS (discovery, CRLF sysv parse, and symlink containment)")
    return 0


_MIN_SYSV_PARTS = 2  # arm-none-eabi-size sysv output has at least "name size" columns
_BYTES_PER_KIB = 1024  # binary kilobyte
_SIZE_TIMEOUT_S = 30


def write_report(dest: Path, content: str) -> None:
    """Atomically write ``content`` to ``dest``, refusing symlink destinations."""
    if dest.is_symlink():
        msg = f"refusing to write through symlink: {dest}"
        raise OSError(msg)
    dest.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix=".app_sizes.", dir=dest.parent)
    tmp_path = Path(tmp_name)
    try:
        tmp_path.chmod(0o600)
        with os.fdopen(fd, "w", encoding="ascii", newline="\n") as fh:
            fh.write(content)
        tmp_path.replace(dest)
    except Exception:
        tmp_path.unlink(missing_ok=True)
        raise


def run_size(size_tool: str, elf: Path) -> AppSizes:
    """Bucket one ELF's sections into text / data / bss totals.

    Uses the sysv format because the default Berkeley output collapses
    sections into fixed columns; sysv lists each section by name, which is
    what allows the buckets to be assigned by name rather than by position.
    """
    result = subprocess.run(  # noqa: S603  # trusted: size_tool comes from shutil.which
        [size_tool, "--format=sysv", "--", str(elf)],
        check=True,
        capture_output=True,
        text=True,
        timeout=_SIZE_TIMEOUT_S,
    )
    return parse_sysv_sizes(elf, result.stdout)


def parse_sysv_sizes(elf: Path, stdout: str, apps_dir: Path = APPS_DIR) -> AppSizes:
    """Parse ``arm-none-eabi-size --format=sysv`` output (LF or CRLF) into size buckets."""
    app_dir = elf.parent.parent
    try:
        name = app_dir.relative_to(apps_dir).as_posix()
    except ValueError:
        name = app_dir.name
    sizes = AppSizes(name=name, elf=elf)
    for raw_line in stdout.splitlines():
        line = raw_line.strip()
        if not line or line.startswith(("section", elf.name)):
            continue
        if line.startswith("Total"):
            continue
        parts = line.split()
        if len(parts) < _MIN_SYSV_PARTS:
            continue
        section = parts[0]
        try:
            size = int(parts[1])
        except ValueError:
            continue
        if any(section.startswith(p) for p in DROP_PREFIXES):
            continue
        sizes.sections.append((section, size))
        if any(section.startswith(p) for p in TEXT_PREFIXES):
            sizes.text += size
        elif any(section.startswith(p) for p in DATA_PREFIXES):
            sizes.data += size
        elif any(section.startswith(p) for p in BSS_PREFIXES):
            sizes.bss += size
    return sizes


def fmt_bytes(n: int) -> str:
    """Return a humanised byte count: `1234` -> `1234 (1.2 KiB)`."""
    if n < _BYTES_PER_KIB:
        return f"{n}"
    return f"{n} ({n / _BYTES_PER_KIB:.1f} KiB)"


def render_summary(rows: list[AppSizes]) -> str:
    """Render the sorted-by-total combined summary table."""
    rows = sorted(rows, key=lambda r: r.total, reverse=True)
    lines = [
        "## Combined summary (sorted by total)",
        "",
        "| App | text | data | bss | total |",
        "|-----|-----:|-----:|----:|------:|",
    ]
    lines.extend(
        f"| `{r.name}` | {fmt_bytes(r.text)} | {fmt_bytes(r.data)} "
        f"| {fmt_bytes(r.bss)} | {fmt_bytes(r.total)} |"
        for r in rows
    )
    if rows:
        n = len(rows)
        smallest = min(rows, key=lambda r: r.total)
        largest = max(rows, key=lambda r: r.total)
        mean = sum(r.total for r in rows) / float(n)
        lines += [
            "",
            "### Stats",
            "",
            f"- Apps measured: **{n}**",
            f"- Smallest: `{smallest.name}` ({fmt_bytes(smallest.total)})",
            f"- Largest:  `{largest.name}` ({fmt_bytes(largest.total)})",
            f"- Mean total: {mean:.0f} bytes ({mean / 1024.0:.1f} KiB)",
        ]
    return "\n".join(lines)


def render_per_app(rows: list[AppSizes]) -> str:
    """Render per-app text/data/bss/total table block."""
    lines = ["## Per-app text/data/bss totals", ""]
    for r in sorted(rows, key=lambda r: r.name):
        lines += [
            f"### `{r.name}`",
            "",
            "| section | size |",
            "|---------|-----:|",
            f"| text  | {fmt_bytes(r.text)} |",
            f"| data  | {fmt_bytes(r.data)} |",
            f"| bss   | {fmt_bytes(r.bss)} |",
            f"| total | {fmt_bytes(r.total)} |",
            "",
            f"_ELF: `{r.elf.relative_to(REPO_ROOT)}`_",
            "",
        ]
    return "\n".join(lines)


def render_full(rows: list[AppSizes]) -> str:
    """Render the full markdown document."""
    head = (
        "# ra8-firmware -- per-application size report\n\n"
        "Local, ignored output generated by `scripts/report/app_sizes.py`. Re-run via\n"
        "`just docs::sizes`. Numbers come from "
        "`arm-none-eabi-size --format=sysv` on each\n"
        "`examples/ek_ra8d2/<tier>/.../<app>/build/<app>.elf`.\n\n"
        "- `text`  -- combined .vectors / .text / .rodata / .gnu.sgstubs /\n"
        "  .init_array / .ARM.exidx (everything that lives in MRAM at runtime).\n"
        "- `data`  -- combined .data / .sdata (initialized RAM).\n"
        "- `bss`   -- combined .bss / .stack_canary / .noinit (zero-init RAM).\n"
        "- `total` -- text + data + bss (on-target footprint; `.debug_*`,\n"
        "  `.ARM.attributes`, and `.option_setting_*` are\n"
        "  excluded because they do not consume target memory).\n\n"
    )
    return head + render_summary(rows) + "\n\n" + render_per_app(rows) + "\n"


def main(argv: list[str] | None = None) -> int:
    """Entry point: collect ELFs, run size, render markdown."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--write", action="store_true", help=f"Also write the output to {DEFAULT_OUT}."
    )
    parser.add_argument(
        "--verbose", action="store_true", help="Print the per-app section breakdown too."
    )
    parser.add_argument(
        "--selftest", action="store_true", help="exercise nested app discovery and exit"
    )
    args = parser.parse_args(argv)

    if args.selftest:
        return run_selftest()

    size_tool = find_size_tool()
    elfs = collect_elfs()
    if problem := input_error(size_tool, elfs):
        print(f"ERROR: {problem}", file=sys.stderr)
        return 1
    # input_error() establishes this; keep the type boundary explicit.
    if size_tool is None:
        return 1

    rows: list[AppSizes] = []
    for elf in elfs:
        try:
            rows.append(run_size(size_tool, elf))
        except (subprocess.CalledProcessError, subprocess.TimeoutExpired, OSError) as exc:
            print(f"ERROR: {SIZE_TOOL} failed for {elf}: {exc}", file=sys.stderr)
            return 1

    rendered = render_full(rows)
    print(rendered)

    if args.write:
        write_report(DEFAULT_OUT, rendered)
        print(f"wrote {DEFAULT_OUT.relative_to(REPO_ROOT)}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
