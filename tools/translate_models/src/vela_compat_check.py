#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Validate compiled `.npub` containers against `libs/core/fw_npu/src/vela.zig`."""

from __future__ import annotations

import argparse
import json
import struct
import sys
from dataclasses import dataclass
from pathlib import Path

# Exact constants from `libs/core/fw_npu/src/vela.zig`.
NPUB_MAGIC = 0x3155_504E  # "NPU1" little-endian
NPUB_VERSION = 1
NPUB_HEADER_BYTES = 32
NPUB_REGION_DESC_BYTES = 16
NPUB_MAX_REGIONS = 8
NPUB_RFLAG_BAKED = 0x1
NPUB_RFLAG_ALIAS = 0x2
COP_FOURCC = 0x3150_4F43  # "COP1" little-endian
COP_ACTION_OPTIMIZER_CONFIG = 1
COP_ACTION_COMMAND_STREAM = 2
COP_ACTION_NOP = 5
COP_OPTIMIZER_CONFIG_WORDS = 3
_COP1_MIN_BYTES = 8
_WORD_BYTES = 4
_CMD0_REG_LO = 0x100
_CMD0_REG_HI = 0x18F
FNV_OFFSET = 0x811C_9DC5
FNV_PRIME = 0x0100_0193
OPCODE_MASK = 0x03FF
MODE_MASK = 0xC000
MODE_PAYLOAD32 = 0x4000
OP_STOP = 0x000
DEFAULT_SRAM_BUDGET_KIB = 1664.0
KNOWN_COMPUTE_OPS = frozenset(
    {0x000, 0x001, 0x002, 0x003, 0x005, 0x006, 0x010, 0x011, 0x012, 0x013}
)


def fnv1a32(data: bytes) -> int:
    """Compute FNV-1a 32-bit digest matching `vela.fnv1a32`."""
    digest = FNV_OFFSET
    for b in data:
        digest = ((digest ^ b) * FNV_PRIME) & 0xFFFF_FFFF
    return digest


@dataclass(frozen=True)
class NpubRegion:
    """Decoded `.npub` region descriptor (`role, flags, size_bytes, data_offset`)."""

    index: int
    role: int
    flags: int
    size_bytes: int
    data_offset: int


@dataclass(frozen=True)
class NpubCheckReport:
    """Validation result for a compiled `.npub` binary."""

    path: str
    size_bytes: int
    version: int
    accel_macs: int
    fnv1a_ok: bool
    region_count: int
    regions: list[NpubRegion]
    cop1_found: bool
    cmd_words: int
    has_stop: bool
    sram_kib: float | None
    cpu_operators: int | None
    errors: list[str]

    @property
    def ok(self) -> bool:
        """True when validation reported zero errors."""
        return not self.errors


@dataclass(frozen=True)
class _ErrorContext:
    path: str
    size_bytes: int
    sram_kib: float | None
    cpu_operators: int | None
    version: int = 0
    accel_macs: int = 0
    region_count: int = 0


def _error_report(ctx: _ErrorContext, errors: list[str]) -> NpubCheckReport:
    return NpubCheckReport(
        path=ctx.path,
        size_bytes=ctx.size_bytes,
        version=ctx.version,
        accel_macs=ctx.accel_macs,
        fnv1a_ok=False,
        region_count=ctx.region_count,
        regions=[],
        cop1_found=False,
        cmd_words=0,
        has_stop=False,
        sram_kib=ctx.sram_kib,
        cpu_operators=ctx.cpu_operators,
        errors=errors,
    )


def _extract_cop1_stream(payload: bytes) -> tuple[bool, bytes | None, list[str]]:
    errors: list[str] = []
    if len(payload) < _COP1_MIN_BYTES or (len(payload) % _WORD_BYTES) != 0:
        return False, None, ["COP1 payload truncated or unaligned"]
    fourcc = struct.unpack_from("<I", payload, 0)[0]
    if fourcc != COP_FOURCC:
        return False, None, [f"bad COP1 fourcc: 0x{fourcc:08x} != 0x{COP_FOURCC:08x}"]
    off = _WORD_BYTES
    cmd_stream: bytes | None = None
    while off < len(payload):
        action = payload[off]
        rsv = payload[off + 1]
        length_words = struct.unpack_from("<H", payload, off + 2)[0]
        off += _WORD_BYTES
        if rsv != 0:
            errors.append(f"non-zero COP1 reserved byte {rsv} at offset {off - _WORD_BYTES}")
        if action == COP_ACTION_OPTIMIZER_CONFIG:
            if length_words != COP_OPTIMIZER_CONFIG_WORDS:
                errors.append(f"unexpected optimizer config length {length_words}")
            off += length_words * _WORD_BYTES
        elif action == COP_ACTION_COMMAND_STREAM:
            end = off + length_words * _WORD_BYTES
            if end > len(payload):
                errors.append("command stream exceeds COP1 payload bounds")
                break
            if cmd_stream is not None:
                errors.append("multiple COP1 command streams present")
            cmd_stream = payload[off:end]
            off = end
        elif action == COP_ACTION_NOP:
            off += length_words * _WORD_BYTES
        else:
            errors.append(f"unknown COP1 driver action {action}")
            break
    if cmd_stream is None:
        errors.append("missing COP1 command stream")
    return True, cmd_stream, errors


def _scan_cmd_stream(cmd_stream: bytes, *, check_cmd0: bool) -> tuple[int, bool, list[str]]:
    errors: list[str] = []
    words = len(cmd_stream) // _WORD_BYTES
    idx = 0
    has_stop = False
    while idx < words:
        w = struct.unpack_from("<I", cmd_stream, idx * _WORD_BYTES)[0]
        opcode = w & OPCODE_MASK
        mode = w & MODE_MASK
        if opcode == OP_STOP:
            has_stop = True
        elif (
            check_cmd0
            and not (_CMD0_REG_LO <= opcode <= _CMD0_REG_HI)
            and opcode not in KNOWN_COMPUTE_OPS
            and (mode & MODE_PAYLOAD32) == 0
        ):
            errors.append(f"unknown cmd0 opcode 0x{opcode:03x} at word {idx}")
        idx += 2 if (mode & MODE_PAYLOAD32) != 0 else 1
    if not has_stop:
        errors.append(
            "command stream missing OP_STOP" if check_cmd0 else "raw command stream missing OP_STOP"
        )
    return words, has_stop, errors


def _check_cop1_and_stream(payload: bytes) -> tuple[bool, int, bool, list[str]]:
    ok_header, cmd_stream, errors = _extract_cop1_stream(payload)
    if not ok_header or cmd_stream is None:
        return ok_header, 0, False, errors
    words, has_stop, stream_errors = _scan_cmd_stream(cmd_stream, check_cmd0=True)
    errors.extend(stream_errors)
    return True, words, has_stop, errors


def _decode_regions(
    data: bytes,
    region_count: int,
    table_end: int,
    total_bytes: int,
) -> tuple[list[NpubRegion], list[str]]:
    regions: list[NpubRegion] = []
    errors: list[str] = []
    for i in range(region_count):
        role, flags, size_bytes, data_off = struct.unpack_from(
            "<4I", data, NPUB_HEADER_BYTES + i * NPUB_REGION_DESC_BYTES
        )
        regions.append(NpubRegion(i, role, flags, size_bytes, data_off))
        if (flags & NPUB_RFLAG_BAKED) != 0 and (
            data_off < table_end or data_off + size_bytes > total_bytes
        ):
            errors.append(
                f"baked region {i} out of bounds: "
                f"off={data_off} size={size_bytes} total={total_bytes}"
            )
    return regions, errors


def _inspect_cmd_blob(cmd_blob: bytes) -> tuple[bool, int, bool, list[str]]:
    if not cmd_blob:
        return False, 0, False, []
    if len(cmd_blob) >= _WORD_BYTES and struct.unpack_from("<I", cmd_blob, 0)[0] == COP_FOURCC:
        _ok, cmd_words, has_stop, c_errs = _check_cop1_and_stream(cmd_blob)
        return True, cmd_words, has_stop, c_errs
    if (len(cmd_blob) % _WORD_BYTES) == 0:
        cmd_words, has_stop, c_errs = _scan_cmd_stream(cmd_blob, check_cmd0=False)
        return False, cmd_words, has_stop, c_errs
    return False, 0, False, ["cmd_stream unaligned (not a multiple of 4 bytes)"]


def check_npub_bytes(
    data: bytes,
    *,
    path: str = "<memory>",
    sram_kib: float | None = None,
    cpu_operators: int | None = None,
    sram_budget_kib: float = DEFAULT_SRAM_BUDGET_KIB,
) -> NpubCheckReport:
    """Validate an `.npub` container against `libs/core/fw_npu/src/vela.zig` `parseNpub`."""
    errors: list[str] = []
    if len(data) < NPUB_HEADER_BYTES:
        return _error_report(
            _ErrorContext(
                path=path, size_bytes=len(data), sram_kib=sram_kib, cpu_operators=cpu_operators
            ),
            ["truncated .npub header"],
        )
    (
        magic,
        version,
        total_bytes,
        region_count,
        cmd_off,
        cmd_len,
        accel_macs,
        expected_fnv,
    ) = struct.unpack_from("<8I", data, 0)
    if magic != NPUB_MAGIC:
        errors.append(f"bad npub magic: 0x{magic:08x} != 0x{NPUB_MAGIC:08x}")
    if version != NPUB_VERSION:
        errors.append(f"unsupported npub version: {version} != {NPUB_VERSION}")
    if total_bytes < NPUB_HEADER_BYTES or total_bytes > len(data):
        errors.append(f"total_bytes out of bounds: header={total_bytes} actual={len(data)}")
        return _error_report(
            _ErrorContext(
                path=path,
                size_bytes=len(data),
                sram_kib=sram_kib,
                cpu_operators=cpu_operators,
                version=version,
                accel_macs=accel_macs,
                region_count=region_count,
            ),
            errors,
        )
    if region_count > NPUB_MAX_REGIONS:
        errors.append(f"region count {region_count} exceeds max_regions={NPUB_MAX_REGIONS}")
        return _error_report(
            _ErrorContext(
                path=path,
                size_bytes=len(data),
                sram_kib=sram_kib,
                cpu_operators=cpu_operators,
                version=version,
                accel_macs=accel_macs,
                region_count=region_count,
            ),
            errors,
        )

    actual_fnv = fnv1a32(data[NPUB_HEADER_BYTES:total_bytes])
    fnv_ok = actual_fnv == expected_fnv
    if not fnv_ok:
        errors.append(f"FNV-1a mismatch: header=0x{expected_fnv:08x} actual=0x{actual_fnv:08x}")

    table_end = NPUB_HEADER_BYTES + region_count * NPUB_REGION_DESC_BYTES
    if table_end > total_bytes:
        errors.append("region descriptor table exceeds total_bytes")
    if cmd_off < table_end or cmd_len == 0 or (cmd_off + cmd_len) > total_bytes:
        errors.append(f"cmd_stream out of bounds: off={cmd_off} len={cmd_len} total={total_bytes}")
        cmd_blob = b""
    else:
        cmd_blob = data[cmd_off : cmd_off + cmd_len]

    regions, reg_errs = _decode_regions(data, region_count, table_end, total_bytes)
    errors.extend(reg_errs)
    cop1_found, cmd_words, has_stop, cmd_errs = _inspect_cmd_blob(cmd_blob)
    errors.extend(cmd_errs)

    if cpu_operators is not None and cpu_operators != 0:
        errors.append(f"Vela reported {cpu_operators} CPU fallback operators (expected 0)")
    if sram_kib is not None and sram_kib > sram_budget_kib:
        errors.append(f"Vela SRAM {sram_kib:.2f} KiB exceeds budget {sram_budget_kib:.2f} KiB")

    return NpubCheckReport(
        path=path,
        size_bytes=len(data),
        version=version,
        accel_macs=accel_macs,
        fnv1a_ok=fnv_ok,
        region_count=region_count,
        regions=regions,
        cop1_found=cop1_found,
        cmd_words=cmd_words,
        has_stop=has_stop,
        sram_kib=sram_kib,
        cpu_operators=cpu_operators,
        errors=errors,
    )


def main(argv: list[str] | None = None) -> int:
    """CLI entry point to validate one or more `.npub` containers."""
    parser = argparse.ArgumentParser(description="Validate .npub against libs/core/fw_npu/src/vela.zig")
    parser.add_argument("npub", nargs="+", type=Path, help="Path(s) to .npub files")
    parser.add_argument("--sram-kib", type=float, default=None)
    parser.add_argument("--cpu-ops", type=int, default=None)
    parser.add_argument("--sram-budget-kib", type=float, default=DEFAULT_SRAM_BUDGET_KIB)
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args(argv)

    reports = []
    failed = False
    for p in args.npub:
        rep = check_npub_bytes(
            p.read_bytes(),
            path=str(p),
            sram_kib=args.sram_kib,
            cpu_operators=args.cpu_ops,
            sram_budget_kib=args.sram_budget_kib,
        )
        reports.append(rep)
        if not rep.ok:
            failed = True
    if args.json:
        payload = [
            r.__dict__ | {"regions": [rg.__dict__ for rg in r.regions], "ok": r.ok} for r in reports
        ]
        print(json.dumps(payload, indent=2))
    else:
        for r in reports:
            status = "PASS" if r.ok else "FAIL"
            fnv_label = "ok" if r.fnv1a_ok else "BAD"
            print(
                f"{status} {r.path}: size={r.size_bytes}B regions={r.region_count} "
                f"fnv1a={fnv_label} cop1={r.cop1_found} "
                f"cmd_words={r.cmd_words} stop={r.has_stop}"
            )
            for e in r.errors:
                print(f"  error: {e}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
