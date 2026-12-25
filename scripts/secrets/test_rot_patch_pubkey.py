#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Unit tests for scripts/secrets/rot_patch_pubkey.py."""

from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rot_patch_pubkey

_EXIT_USAGE = 2

_SAMPLE_ROT_ZIG = """const rot = @import("ra8_rot.zig");

const root_public_key = [rot.Size.pubkey_bytes]u8{
    0x00, 0x00, 0x00, 0x00,
};

pub fn keepMe() u32 {
    return 1;
}
"""


def _expect(condition: bool, message: str) -> None:
    if not condition:
        raise AssertionError(message)


class TestRotPatchPubkey(unittest.TestCase):
    """Verify root_public_key patching and fail-closed error handling."""

    def test_patches_zig_and_legacy_c_snippets(self) -> None:
        """Both Zig byte snippets and legacy 0xNNu C snippets patch rot.zig cleanly."""
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            rot_zig = tmp_path / "rot.zig"
            rot_zig.write_text(_SAMPLE_ROT_ZIG, encoding="ascii")

            snippet = tmp_path / "pubkey.c"
            snippet.write_text(
                "// generated snippet\n    0x04u, 0x11U, 0x22u, 0x33,\n",
                encoding="ascii",
            )

            rc = rot_patch_pubkey.main(["rot_patch_pubkey.py", str(rot_zig), str(snippet)])
            _expect(rc == 0, f"expected rc=0, got {rc}")
            patched = rot_zig.read_text(encoding="ascii")
            _expect("0x04, 0x11, 0x22, 0x33," in patched, "u/U suffixes not stripped")
            _expect("0x00, 0x00, 0x00, 0x00," not in patched, "old placeholder still present")
            _expect("pub fn keepMe() u32 {" in patched, "surrounding code corrupted")

    def test_rejects_bad_arity_empty_snippet_and_missing_anchor(self) -> None:
        """Bad CLI arity returns 2; empty snippet or missing anchor fails closed."""
        rc = rot_patch_pubkey.main(["rot_patch_pubkey.py"])
        _expect(rc == _EXIT_USAGE, f"expected rc={_EXIT_USAGE}, got {rc}")

        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            rot_zig = tmp_path / "rot.zig"
            rot_zig.write_text(_SAMPLE_ROT_ZIG, encoding="ascii")

            empty_snippet = tmp_path / "empty.txt"
            empty_snippet.write_text("// no hex bytes here\n", encoding="ascii")
            exited_empty = False
            try:
                rot_patch_pubkey.patch(str(rot_zig), str(empty_snippet))
            except SystemExit:
                exited_empty = True
            _expect(exited_empty, "expected SystemExit on snippet without 0x.. lines")

            no_anchor = tmp_path / "no_anchor.zig"
            no_anchor.write_text("pub const x: u32 = 1;\n", encoding="ascii")
            good_snippet = tmp_path / "good.zig"
            good_snippet.write_text("    0x04, 0xAA,\n", encoding="ascii")
            exited_anchor = False
            try:
                rot_patch_pubkey.patch(str(no_anchor), str(good_snippet))
            except SystemExit:
                exited_anchor = True
            _expect(exited_anchor, "expected SystemExit when root_public_key is absent")


if __name__ == "__main__":
    unittest.main()
