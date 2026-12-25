#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Unit tests for scripts/gen/gen_library_zig.py and scripts/gen/gen_dev_key_zig.py."""

from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import gen_dev_key_zig
import gen_library_zig

_EXIT_USAGE = 2


def _expect(condition: bool, message: str) -> None:
    if not condition:
        raise AssertionError(message)


class TestGenLibraryZig(unittest.TestCase):
    """Verify legacy library.h parsing and Zig emission."""

    def test_generates_zig_and_bins_for_7_and_8_field_entries(self) -> None:
        """Both 7-field and 8-field library_book_t records emit exact blobs and Zig code."""
        header = """
/* Leading block comment */
static const uint8_t k_book0[] = { 0x52, 0x41, /* mid */ 0x42, 4u };
static const uint8_t k_thumb0[] = { 1, 2, 3 };
static const uint8_t k_empty[] = { };

static const library_book_t k_library[] = {
    // 7-field entry (thumb_len inferred from k_thumb0)
    { k_book0, 4U, k_thumb0, 64U, 96U, "A, \\"Quoted\\" Title", "Author One" },
    /* 8-field entry with NULL blob and empty thumb */
    { NULL, 0U, k_empty, 0U, 0U, 0U, "Empty Book", "Author Two" },
};
"""
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            hdr = tmp_path / "library.h"
            out_dir = tmp_path / "out"
            hdr.write_text(header, encoding="utf-8")

            rc = gen_library_zig.main(["gen_library_zig.py", str(hdr), str(out_dir)])
            _expect(rc == 0, f"expected rc=0, got {rc}")

            _expect(
                (out_dir / "k_book0.bin").read_bytes() == bytes([0x52, 0x41, 0x42, 4]),
                "k_book0.bin byte mismatch",
            )
            _expect(
                (out_dir / "k_thumb0.bin").read_bytes() == bytes([1, 2, 3]),
                "k_thumb0.bin byte mismatch",
            )
            _expect(not (out_dir / "k_empty.bin").exists(), "empty array should not emit .bin")

            zig_text = (out_dir / "library_data.zig").read_text(encoding="utf-8")
            _expect(
                'const blob_k_book0: [4]u8 align(4) = @embedFile("k_book0.bin").*;' in zig_text,
                "missing blob_k_book0 declaration",
            )
            _expect(
                'const blob_k_thumb0: [3]u8 align(4) = @embedFile("k_thumb0.bin").*;' in zig_text,
                "missing blob_k_thumb0 declaration",
            )
            _expect(
                ".blob = &blob_k_book0, .len = 4, .thumb = &blob_k_thumb0, .thumb_len = 3, "
                '.thumb_w = 64, .thumb_h = 96, .title = "A, \\"Quoted\\" Title", '
                '.author = "Author One"' in zig_text,
                "missing 7-field entry emission",
            )
            _expect(
                ".blob = null, .len = 0, .thumb = null, .thumb_len = 0, "
                '.thumb_w = 0, .thumb_h = 0, .title = "Empty Book", .author = "Author Two"'
                in zig_text,
                "missing 8-field entry emission",
            )
            _expect("return 2;" in zig_text, "missing sh_library_count() return 2")

    def test_rejects_bad_argc_and_unexpected_field_count(self) -> None:
        """Bad CLI arity returns exit code 2; malformed entries raise LibraryHeaderError."""
        rc = gen_library_zig.main(["gen_library_zig.py"])
        _expect(rc == _EXIT_USAGE, f"expected rc={_EXIT_USAGE}, got {rc}")
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            hdr = tmp_path / "bad.h"
            hdr.write_text(
                'static const library_book_t k_library[] = { { NULL, 0U, "short" } };\n',
                encoding="utf-8",
            )
            raised = False
            try:
                gen_library_zig.main(["gen_library_zig.py", str(hdr), str(tmp_path / "out")])
            except gen_library_zig.LibraryHeaderError:
                raised = True
            _expect(raised, "expected LibraryHeaderError for malformed entry")


class TestGenDevKeyZig(unittest.TestCase):
    """Verify optional DFU dev key C header parsing and Zig emission."""

    def test_stub_mode_without_header(self) -> None:
        """Omitting --header emits a stub getter returning false."""
        with tempfile.TemporaryDirectory() as tmp:
            out_file = Path(tmp) / "dfu_dev_key_opt.zig"
            rc = gen_dev_key_zig.main(["--out", str(out_file)])
            _expect(rc == 0, f"expected rc=0, got {rc}")
            text = out_file.read_text(encoding="utf-8")
            _expect("return false;" in text, "stub should return false")
            _expect("k_dev_key" not in text, "stub should not emit k_dev_key")

    def test_valid_header_and_error_paths(self) -> None:
        """Valid C dev key header emits k_dev_key; malformed headers fail closed."""
        priv = ", ".join(f"0x{i:02x}u" for i in range(32))
        fp = ", ".join(f"0x{i:02x}" for i in range(12))
        hdr_text = (
            "static const ra8_dfu_enc_key_record_t k_dev = {\n"
            "    .magic = 0x5238444Bu,\n"
            "    .version = 1U,\n"
            "    .flags = 0x00000001u,\n"
            "    .key_id = 7U,\n"
            f"    .priv_scalar = {{ {priv} }},\n"
            f"    .pub_fingerprint = {{ {fp} }},\n"
            "    .crc32 = 0xCAFEBABEu,\n"
            "};\n"
        )
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            hdr = tmp_path / "dev_key.h"
            out_file = tmp_path / "dfu_dev_key_opt.zig"
            hdr.write_text(hdr_text, encoding="utf-8")

            rc = gen_dev_key_zig.main(["--header", str(hdr), "--out", str(out_file)])
            _expect(rc == 0, f"expected rc=0, got {rc}")
            text = out_file.read_text(encoding="utf-8")
            _expect(".magic = 0x5238444B," in text, "missing magic")
            _expect(".key_id = 7," in text, "missing key_id")
            _expect(".crc32 = 0xCAFEBABE," in text, "missing crc32")
            _expect("return true;" in text, "missing return true")

            missing_field = tmp_path / "missing_magic.h"
            missing_field.write_text(".version = 1,\n", encoding="utf-8")
            raised_missing = False
            try:
                gen_dev_key_zig.main(["--header", str(missing_field), "--out", str(out_file)])
            except gen_dev_key_zig.HeaderFormatError:
                raised_missing = True
            _expect(raised_missing, "expected HeaderFormatError on missing .magic")

            short_arr = tmp_path / "short_arr.h"
            short_arr.write_text(
                hdr_text.replace(priv, "0x01, 0x02"),
                encoding="utf-8",
            )
            raised_short = False
            try:
                gen_dev_key_zig.main(["--header", str(short_arr), "--out", str(out_file)])
            except gen_dev_key_zig.HeaderFormatError:
                raised_short = True
            _expect(raised_short, "expected HeaderFormatError on short .priv_scalar")


if __name__ == "__main__":
    unittest.main()
