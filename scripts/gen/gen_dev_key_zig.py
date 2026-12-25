#!/usr/bin/env python3
"""Generate dfu_dev_key_opt.zig from an optional C dev decryption key header."""

from __future__ import annotations

import argparse
import re
from pathlib import Path


class HeaderFormatError(ValueError):
    """Raised when an expected field is missing or malformed in the dev key header."""


def _parse_u32(text: str, field: str) -> str:
    m = re.search(rf"\.{field}\s*=\s*(0x[0-9a-fA-F]+|\d+)[uUlL]*", text)
    if not m:
        msg = f"missing .{field} in dev key header"
        raise HeaderFormatError(msg)
    return m.group(1)


def _parse_bytes(text: str, field: str, expected_len: int) -> list[str]:
    m = re.search(rf"\.{field}\s*=\s*\{{(.*?)\}}", text, re.DOTALL)
    if not m:
        msg = f"missing .{field} array in dev key header"
        raise HeaderFormatError(msg)
    vals = [tok.rstrip("uUlL") for tok in re.findall(r"(?:0x[0-9a-fA-F]+|\d+)[uUlL]*", m.group(1))]
    if len(vals) != expected_len:
        msg = f".{field} expected {expected_len} bytes, got {len(vals)}"
        raise HeaderFormatError(msg)
    return vals


def main(argv: list[str] | None = None) -> int:
    """Parse optional dev key C header and emit dfu_dev_key_opt.zig."""
    ap = argparse.ArgumentParser()
    ap.add_argument("--header", default="")
    ap.add_argument("--out", required=True)
    args = ap.parse_args(argv)

    out_path = Path(args.out)
    out_path.parent.mkdir(parents=True, exist_ok=True)

    lines = [
        "// Generated at build time by scripts/gen/gen_dev_key_zig.py.",
        "pub const ra8_dfu_enc_key_record_t = extern struct {",
        "    magic: u32 = 0,",
        "    version: u32 = 0,",
        "    flags: u32 = 0,",
        "    key_id: u32 = 0,",
        "    priv_scalar: [32]u8 = @splat(0),",
        "    pub_fingerprint: [12]u8 = @splat(0),",
        "    crc32: u32 = 0,",
        "};",
        "",
    ]

    if not args.header:
        stub_sig = "export fn blc_opt_in_dev_key_get(_: *ra8_dfu_enc_key_record_t)"
        lines.extend(
            [
                f"{stub_sig} callconv(.c) bool {{",
                "    return false;",
                "}",
                "",
            ]
        )
    else:
        hdr_text = Path(args.header).read_text(encoding="utf-8")
        magic = _parse_u32(hdr_text, "magic")
        version = _parse_u32(hdr_text, "version")
        flags = _parse_u32(hdr_text, "flags")
        key_id = _parse_u32(hdr_text, "key_id")
        crc32 = _parse_u32(hdr_text, "crc32")
        priv = ", ".join(_parse_bytes(hdr_text, "priv_scalar", 32))
        fp = ", ".join(_parse_bytes(hdr_text, "pub_fingerprint", 12))
        sig = "export fn blc_opt_in_dev_key_get(out_record: *ra8_dfu_enc_key_record_t)"
        lines.extend(
            [
                "const k_dev_key = ra8_dfu_enc_key_record_t{",
                f"    .magic = {magic},",
                f"    .version = {version},",
                f"    .flags = {flags},",
                f"    .key_id = {key_id},",
                f"    .priv_scalar = .{{ {priv} }},",
                f"    .pub_fingerprint = .{{ {fp} }},",
                f"    .crc32 = {crc32},",
                "};",
                "",
                f"{sig} callconv(.c) bool {{",
                "    out_record.* = k_dev_key;",
                "    return true;",
                "}",
                "",
            ]
        )

    out_path.write_text("\n".join(lines), encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
