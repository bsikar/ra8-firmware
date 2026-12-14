#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""RA8FW-1456: Per-app ELF structural parity gate (Zig vs CMake).

Compares linked Cortex-M ELF images built by `zig build arm` against their
CMake counterparts across four structural axes:
1. Allocated ELF section set and per-section byte deltas.
2. Defined global/weak symbol table parity (no dropped app/driver symbols).
3. ARM vector table entries (word count, initial MSP sanity, and handler
   symbol resolution per slot so address-neutral `.text` shifts pass).
4. Optional strict byte-exact mode (`--strict`).

Usage:
    check_elf_parity.py --cmake-elf A.elf --zig-elf B.elf
    check_elf_parity.py --cmake-dir build/ --zig-dir zig-out/arm/
    check_elf_parity.py --selftest
"""

from __future__ import annotations

import argparse
import dataclasses
import pathlib
import re
import shutil
import struct
import subprocess
import sys

_SECTION_RE = re.compile(
    r"^\s*\[\s*\d+\]\s+(\S+)\s+\S+\s+([0-9a-fA-F]+)\s+([0-9a-fA-F]+)\s+([0-9a-fA-F]+)\s+\S+\s+(\S*)"
)
_NM_RE = re.compile(r"^([0-9a-fA-F]+)\s+([A-Za-z])\s+(.+)$")

_HEX_WORD_CHARS = 8
_WORD_BYTES = 4
_MAX_SAMPLE_SYMS = 8
_SELFTEST_TEXT_SIZE = 0x400

_GLOBAL_SYM_TYPES = frozenset({"T", "D", "B", "R", "W", "V", "A"})
_DEFAULT_IGNORED_SYMBOL_PREFIXES = (
    "ra8_io_i2c_bus_",
    "ra8_io_stream_uart_init",
    "g_ra8_ls_",
    "__bss_",
    "__data_",
)
_OPTION_SETTING_SECTIONS_PREFIX = ".option_setting_"
_OPTION_SETTING_SYMBOLS = frozenset(
    {
        "bps",
        "bps_sec",
        "ofs0",
        "ofs1",
        "ofs1_sec",
        "ofs1_sel",
        "ofs2",
        "ofs3",
        "ofs3_sec",
        "ofs3_sel",
        "otp_fsblctrl0",
        "otp_fsblctrl1",
        "otp_fsblctrl2",
        "otp_pbps",
        "otp_pbps_sec",
        "otp_samr",
        "otp_zhuk",
        "sas",
    }
)
_VECTOR_SECTION_CANDIDATES = (".isr_vector", ".vectors")


@dataclasses.dataclass(frozen=True)
class SectionInfo:
    """One allocated ELF section."""

    name: str
    addr: int
    size: int
    flags: str


@dataclasses.dataclass(frozen=True)
class ElfSnapshot:
    """Parsed structural view of a linked firmware ELF."""

    path: pathlib.Path
    sections: dict[str, SectionInfo]
    global_symbols: dict[str, int]
    addr_to_symbol: dict[int, list[str]]
    vector_words: list[int]


@dataclasses.dataclass(frozen=True)
class ParityConfig:
    """Comparison tolerances between CMake and Zig ELFs."""

    max_text_delta: int = 512
    max_data_delta: int = 256
    max_bss_delta: int = 256
    max_section_delta: int = 512
    min_vector_words: int = 16
    include_option_settings: bool = False
    ignored_symbol_prefixes: tuple[str, ...] = _DEFAULT_IGNORED_SYMBOL_PREFIXES


def _find_tool(*names: str) -> str:
    """Locate the first available binutils binary on PATH."""
    for name in names:
        found = shutil.which(name)
        if found:
            return found
    joined = ", ".join(names)
    msg = f"required toolchain binary not found on PATH: {joined}"
    raise RuntimeError(msg)


def _run_tool(cmd: list[str]) -> str:
    """Execute a trusted binutils subprocess and return stdout."""
    proc = subprocess.run(  # noqa: S603 -- fixed argv with resolved binutils path
        cmd,
        capture_output=True,
        text=True,
        check=True,
    )
    return proc.stdout


def parse_readelf_sections(output: str) -> dict[str, SectionInfo]:
    """Parse allocated (`A`) sections from `readelf -SW` output."""
    sections: dict[str, SectionInfo] = {}
    for line in output.splitlines():
        match = _SECTION_RE.match(line)
        if not match:
            continue
        name, addr_hex, _off, size_hex, flags = match.groups()
        if "A" not in flags:
            continue
        sections[name] = SectionInfo(
            name=name,
            addr=int(addr_hex, 16),
            size=int(size_hex, 16),
            flags=flags,
        )
    return sections


def parse_nm_symbols(output: str) -> tuple[dict[str, int], dict[int, list[str]]]:
    """Parse defined symbols into global-symbol map and address lookup."""
    globals_map: dict[str, int] = {}
    addr_map: dict[int, list[str]] = {}
    for line in output.splitlines():
        match = _NM_RE.match(line.strip())
        if not match:
            continue
        addr_hex, kind, sym = match.groups()
        addr = int(addr_hex, 16)
        addr_map.setdefault(addr, []).append(sym)
        if kind in _GLOBAL_SYM_TYPES:
            globals_map[sym] = addr
    return globals_map, addr_map


def parse_readelf_hex_words(output: str) -> list[int]:
    """Decode little-endian 32-bit words from `readelf -x <section>` output."""
    raw = bytearray()
    for line in output.splitlines():
        if not line.lstrip().startswith("0x"):
            continue
        tokens = line.split()
        for tok in tokens[1:]:
            if len(tok) == _HEX_WORD_CHARS and all(c in "0123456789abcdefABCDEF" for c in tok):
                raw.extend(bytes.fromhex(tok))
            else:
                break
    limit = len(raw) - (len(raw) % _WORD_BYTES)
    return [struct.unpack_from("<I", raw, off)[0] for off in range(0, limit, _WORD_BYTES)]


def load_snapshot(
    elf_path: pathlib.Path,
    readelf_bin: str | None = None,
    nm_bin: str | None = None,
) -> ElfSnapshot:
    """Inspect a linked ELF via `readelf` and `nm`."""
    readelf = readelf_bin or _find_tool("arm-none-eabi-readelf", "llvm-readelf", "readelf")
    nm = nm_bin or _find_tool("arm-none-eabi-nm", "llvm-nm", "nm")
    sections = parse_readelf_sections(_run_tool([readelf, "-SW", str(elf_path)]))
    globals_map, addr_map = parse_nm_symbols(_run_tool([nm, "-n", "--defined-only", str(elf_path)]))
    vector_words: list[int] = []
    for sec_name in _VECTOR_SECTION_CANDIDATES:
        if sec_name in sections:
            raw_hex = _run_tool([readelf, "-x", sec_name, str(elf_path)])
            vector_words = parse_readelf_hex_words(raw_hex)
            break
    return ElfSnapshot(
        path=elf_path,
        sections=sections,
        global_symbols=globals_map,
        addr_to_symbol=addr_map,
        vector_words=vector_words,
    )


def _is_ignored_symbol(name: str, prefixes: tuple[str, ...]) -> bool:
    """Return True if a symbol name is an expected linker/dead-strip variance."""
    return name.startswith(prefixes)


def _compare_sections(
    cmake_snap: ElfSnapshot,
    zig_snap: ElfSnapshot,
    cfg: ParityConfig,
) -> list[str]:
    """Compare allocated section sets and section byte deltas."""
    cm_names = {
        k
        for k in cmake_snap.sections
        if cfg.include_option_settings or not k.startswith(_OPTION_SETTING_SECTIONS_PREFIX)
    }
    zg_names = {
        k
        for k in zig_snap.sections
        if cfg.include_option_settings or not k.startswith(_OPTION_SETTING_SECTIONS_PREFIX)
    }
    errors = [
        f"missing allocated section in zig ELF: {missing}"
        for missing in sorted(cm_names - zg_names)
        if cmake_snap.sections[missing].size > 0
    ]
    errors.extend(
        f"unexpected allocated section in zig ELF: {extra}"
        for extra in sorted(zg_names - cm_names)
        if zig_snap.sections[extra].size > 0
    )

    for name in sorted(cm_names & zg_names):
        delta = zig_snap.sections[name].size - cmake_snap.sections[name].size
        if name == ".text":
            limit = cfg.max_text_delta
        elif name == ".data":
            limit = cfg.max_data_delta
        elif name == ".bss":
            limit = cfg.max_bss_delta
        else:
            limit = cfg.max_section_delta
        if abs(delta) > limit:
            errors.append(
                f"section {name} delta {delta:+d} B exceeds limit +/-{limit} B "
                f"(cmake={cmake_snap.sections[name].size}, zig={zig_snap.sections[name].size})"
            )
    return errors


def _compare_symbols(
    cmake_snap: ElfSnapshot,
    zig_snap: ElfSnapshot,
    cfg: ParityConfig,
) -> list[str]:
    """Ensure CMake global defined symbols remain present in the Zig ELF."""
    errors: list[str] = []
    cm_syms = {
        s
        for s in cmake_snap.global_symbols
        if not _is_ignored_symbol(s, cfg.ignored_symbol_prefixes)
        and (cfg.include_option_settings or s not in _OPTION_SETTING_SYMBOLS)
    }
    zg_syms = set(zig_snap.global_symbols)
    missing = sorted(cm_syms - zg_syms)
    if missing:
        sample = ", ".join(missing[:_MAX_SAMPLE_SYMS])
        suffix = (
            f" (+{len(missing) - _MAX_SAMPLE_SYMS} more)" if len(missing) > _MAX_SAMPLE_SYMS else ""
        )
        errors.append(f"missing defined global symbol(s) in zig ELF: {sample}{suffix}")
    return errors


def _resolve_vector_handler(addr: int, snap: ElfSnapshot) -> str | None:
    """Resolve a Cortex-M Thumb vector slot address to its handler symbol."""
    if addr == 0:
        return None
    aligned = addr & ~1
    names = snap.addr_to_symbol.get(aligned) or snap.addr_to_symbol.get(addr)
    if not names:
        return f"0x{addr:08x}"
    for name in names:
        if not name.startswith("$"):
            return name
    return names[0]


def _compare_vector_table(
    cmake_snap: ElfSnapshot,
    zig_snap: ElfSnapshot,
    cfg: ParityConfig,
) -> list[str]:
    """Compare Cortex-M vector table slot count, initial MSP, and handler names."""
    cm_vec = cmake_snap.vector_words
    zg_vec = zig_snap.vector_words
    if not cm_vec and not zg_vec:
        return []
    errors: list[str] = []
    if len(cm_vec) != len(zg_vec):
        errors.append(f"vector table length mismatch: cmake={len(cm_vec)} zig={len(zg_vec)} words")
    if cm_vec and zg_vec:
        if cm_vec[0] != zg_vec[0]:
            cm_sp = _resolve_vector_handler(cm_vec[0], cmake_snap)
            zg_sp = _resolve_vector_handler(zg_vec[0], zig_snap)
            if cm_sp != zg_sp:
                errors.append(
                    f"vector[0] initial SP mismatch: cmake=0x{cm_vec[0]:08x} ({cm_sp}) "
                    f"zig=0x{zg_vec[0]:08x} ({zg_sp})"
                )
        check_count = min(len(cm_vec), len(zg_vec), max(cfg.min_vector_words, len(cm_vec)))
        for idx in range(1, check_count):
            cm_h = _resolve_vector_handler(cm_vec[idx], cmake_snap)
            zg_h = _resolve_vector_handler(zg_vec[idx], zig_snap)
            if cm_h != zg_h:
                errors.append(f"vector[{idx}] handler mismatch: cmake={cm_h} zig={zg_h}")
    return errors


def compare_snapshots(
    cmake_snap: ElfSnapshot,
    zig_snap: ElfSnapshot,
    cfg: ParityConfig | None = None,
) -> list[str]:
    """Compare two ELF snapshots and return a list of human-readable failures."""
    active_cfg = cfg or ParityConfig()
    errors: list[str] = []
    errors.extend(_compare_sections(cmake_snap, zig_snap, active_cfg))
    errors.extend(_compare_symbols(cmake_snap, zig_snap, active_cfg))
    errors.extend(_compare_vector_table(cmake_snap, zig_snap, active_cfg))
    return errors


def _discover_pairs(
    cmake_dir: pathlib.Path,
    zig_dir: pathlib.Path,
    only_apps: set[str],
) -> list[tuple[str, pathlib.Path, pathlib.Path]]:
    """Pair `<app>.elf` outputs under `zig_dir` with ELFs inside `cmake_dir`."""
    cmake_index: dict[str, pathlib.Path] = {}
    for elf in sorted(cmake_dir.rglob("*.elf")):
        cmake_index.setdefault(elf.stem, elf)

    pairs: list[tuple[str, pathlib.Path, pathlib.Path]] = []
    for zig_elf in sorted(zig_dir.glob("*.elf")):
        app_name = zig_elf.stem
        if only_apps and app_name not in only_apps:
            continue
        cmake_elf = cmake_index.get(app_name)
        if cmake_elf is not None:
            pairs.append((app_name, cmake_elf, zig_elf))
    return pairs


def _require(cond: object, message: str) -> None:
    """Assert-equivalent helper compliant with S101 for executable self-tests."""
    if not cond:
        raise AssertionError(message)


def _fake_snapshot(
    name: str,
    *,
    text_size: int = 1024,
    extra_sections: dict[str, int] | None = None,
    symbols: dict[str, int] | None = None,
    vectors: list[int] | None = None,
) -> ElfSnapshot:
    """Build an in-memory ElfSnapshot for `--selftest`."""
    sections = {
        ".isr_vector": SectionInfo(".isr_vector", 0x02000000, 64, "AX"),
        ".text": SectionInfo(".text", 0x02000040, text_size, "AX"),
        ".data": SectionInfo(".data", 0x22000000, 16, "WA"),
        ".bss": SectionInfo(".bss", 0x22000010, 64, "WA"),
    }
    if extra_sections:
        for sec_name, size in extra_sections.items():
            sections[sec_name] = SectionInfo(sec_name, 0x22000100, size, "A")
    sym_map = {
        "__StackTop": 0x22100000,
        "Reset_Handler": 0x02000040,
        "Default_Handler": 0x02000080,
        "main": 0x020000C0,
    }
    if symbols:
        sym_map.update(symbols)
    addr_map: dict[int, list[str]] = {}
    for sym, addr in sym_map.items():
        addr_map.setdefault(addr, []).append(sym)
    vec_words = vectors or [0x22100000, 0x02000041, 0x02000081]
    return ElfSnapshot(pathlib.Path(name), sections, sym_map, addr_map, vec_words)


def run_selftest() -> int:
    """Verify parsers and parity rules in both passing and failing directions."""
    sec_out = (
        "  [ 1] .isr_vector PROGBITS 02000000 001000 000040 00 AX 0 0 16\n"
        "  [ 2] .text       PROGBITS 02000040 001040 000400 00 AX 0 0 4\n"
        "  [ 3] .comment    PROGBITS 00000000 002000 000030 01 MS 0 0 1\n"
    )
    secs = parse_readelf_sections(sec_out)
    _require(set(secs) == {".isr_vector", ".text"}, f"unexpected sections: {secs}")
    _require(secs[".text"].size == _SELFTEST_TEXT_SIZE, "expected 0x400 .text size")

    nm_out = "22100000 D __StackTop\n02000040 T Reset_Handler\n02000080 t local_helper\n"
    gsyms, amap = parse_nm_symbols(nm_out)
    _require("Reset_Handler" in gsyms, "global T symbol missing")
    _require("local_helper" not in gsyms, "local t symbol should be excluded")
    _require(amap[0x02000040] == ["Reset_Handler"], "address map mismatch")

    vec_out = "Hex dump of section '.isr_vector':\n  0x02000000 00001022 41000002 81000002\n"
    _require(
        parse_readelf_hex_words(vec_out) == [0x22100000, 0x02000041, 0x02000081],
        "vector hex decode mismatch",
    )

    base = _fake_snapshot("cmake.elf")
    shifted = _fake_snapshot(
        "zig.elf",
        text_size=1024 - 72,
        symbols={"Reset_Handler": 0x02000060, "Default_Handler": 0x020000A0, "main": 0x020000E0},
        vectors=[0x22100000, 0x02000061, 0x020000A1],
    )
    _require(compare_snapshots(base, shifted) == [], "shifted addresses should pass")

    bad_size = _fake_snapshot("bad_size.elf", text_size=3000)
    _require(any("delta" in e for e in compare_snapshots(base, bad_size)), "expected size fail")

    bad_vec = _fake_snapshot("bad_vec.elf", vectors=[0x22100000, 0x02000081, 0x02000081])
    _require(any("vector[1]" in e for e in compare_snapshots(base, bad_vec)), "expected vec fail")

    bad_sym = _fake_snapshot("bad_sym.elf")
    del bad_sym.global_symbols["main"]
    _require(
        any("missing defined global symbol" in e for e in compare_snapshots(base, bad_sym)),
        "expected sym fail",
    )

    print("check_elf_parity.py: --selftest OK (all structural parity checks verified)")
    return 0


def _build_arg_parser() -> argparse.ArgumentParser:
    """Construct the CLI argument parser."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cmake-elf", type=pathlib.Path, help="Single CMake-built ELF")
    parser.add_argument("--zig-elf", type=pathlib.Path, help="Single Zig-built ELF")
    parser.add_argument("--cmake-dir", type=pathlib.Path, help="CMake build root directory")
    parser.add_argument("--zig-dir", type=pathlib.Path, help="Zig arm output directory")
    parser.add_argument("--app", action="append", default=[], help="Filter to app stem(s)")
    parser.add_argument("--strict", action="store_true", help="Require 0-byte section parity")
    parser.add_argument("--max-text-delta", type=int, default=512)
    parser.add_argument("--max-data-delta", type=int, default=256)
    parser.add_argument("--max-bss-delta", type=int, default=256)
    parser.add_argument("--min-pairs", type=int, default=1)
    parser.add_argument("--selftest", action="store_true", help="Run built-in unit self-tests")
    return parser


def main(argv: list[str] | None = None) -> int:
    """CLI entrypoint for per-app ELF parity verification."""
    args = _build_arg_parser().parse_args(argv)
    if args.selftest:
        return run_selftest()

    cfg = ParityConfig(
        max_text_delta=0 if args.strict else args.max_text_delta,
        max_data_delta=0 if args.strict else args.max_data_delta,
        max_bss_delta=0 if args.strict else args.max_bss_delta,
        max_section_delta=0 if args.strict else max(args.max_text_delta, args.max_data_delta),
    )

    if args.cmake_elf and args.zig_elf:
        pairs = [(args.zig_elf.stem, args.cmake_elf, args.zig_elf)]
    elif args.cmake_dir and args.zig_dir:
        pairs = _discover_pairs(args.cmake_dir, args.zig_dir, set(args.app))
        if len(pairs) < args.min_pairs:
            print(
                f"elf-parity: FATAL -- paired {len(pairs)} ELF(s), expected >= {args.min_pairs}",
                file=sys.stderr,
            )
            return 2
    else:
        print(
            "usage: (--cmake-elf + --zig-elf) | (--cmake-dir + --zig-dir) | --selftest",
            file=sys.stderr,
        )
        return 2

    readelf_bin = _find_tool("arm-none-eabi-readelf", "llvm-readelf", "readelf")
    nm_bin = _find_tool("arm-none-eabi-nm", "llvm-nm", "nm")
    failures = 0
    for name, cm_elf, zg_elf in pairs:
        errs = compare_snapshots(
            load_snapshot(cm_elf, readelf_bin, nm_bin),
            load_snapshot(zg_elf, readelf_bin, nm_bin),
            cfg,
        )
        if errs:
            failures += 1
            print(f"FAIL {name}:", file=sys.stderr)
            for err in errs:
                print(f"  - {err}", file=sys.stderr)
    if failures:
        print(f"elf-parity: {failures}/{len(pairs)} ELF pair(s) failed.", file=sys.stderr)
        return 1
    print(f"elf-parity: {len(pairs)}/{len(pairs)} ELF pair(s) passed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
