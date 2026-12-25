#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Unit tests for ``scripts/secrets/dfu_enc_key_provision.py``."""

from __future__ import annotations

import stat
import struct
import sys
import tempfile
import unittest
import zlib
from collections.abc import Callable
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import dfu_enc_key_provision as prov

TEST_KEY_ID = 11
GOLDEN_KEY_ID = 42
GOLDEN_CRC32 = 0x7FA26CE3


def _expect(condition: bool, message: str) -> None:
    if not condition:
        raise AssertionError(message)


def _expect_eq(actual: object, expected: object) -> None:
    if actual != expected:
        msg = f"expected {expected!r}, got {actual!r}"
        raise AssertionError(msg)


def _expect_nonzero_exit(fn: Callable[[], object]) -> None:
    try:
        fn()
    except SystemExit as exc:
        if exc.code in (0, None):
            msg = f"expected non-zero SystemExit, got {exc.code!r}"
            raise AssertionError(msg) from exc
        return
    msg = "expected SystemExit, but call succeeded"
    raise AssertionError(msg)


class TestDfuEncKeyProvision(unittest.TestCase):
    """Exercise key generation, scalar bounds, OTP sealing, and verification."""

    def test_selftest_roundtrip(self) -> None:
        """End-to-end selftest passes cleanly and targets GP-OTP 0x02E076A0."""
        _expect_eq(prov.EXTRA_MRAM_ADDR, 0x02E076A0)
        _expect_eq(prov.main(["selftest"]), 0)

    def test_provision_refuses_overwrite_without_force(self) -> None:
        """Private key outputs are never silently overwritten."""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            priv = root / "k.pem"
            otp = root / "k.otp.bin"
            argv = ["provision", "--priv-pem", str(priv), "--otp-bin", str(otp)]
            _expect_eq(prov.main(argv), 0)
            _expect_nonzero_exit(lambda: prov.main(argv))

    def test_scalar_bounds_rejection(self) -> None:
        """Degenerate and out-of-range scalars (0, all-FF, n, n+1) are rejected."""
        order_be = prov.P256_ORDER.to_bytes(prov.PRIVKEY_BYTES, "big")
        n_minus_1 = (prov.P256_ORDER - 1).to_bytes(prov.PRIVKEY_BYTES, "big")
        n_plus_1 = (prov.P256_ORDER + 1).to_bytes(prov.PRIVKEY_BYTES, "big")
        one = (1).to_bytes(prov.PRIVKEY_BYTES, "big")

        prov.validate_p256_scalar(one)
        prov.validate_p256_scalar(n_minus_1)

        for bad in (b"\x00" * 32, b"\xff" * 32, order_be, n_plus_1, b"\x01" * 31):
            _expect_nonzero_exit(lambda b=bad: prov.validate_p256_scalar(b))

    def test_verify_rejects_blank_tampered_and_bad_scalar_records(self) -> None:
        """Blank, bad-CRC, bad-magic, and out-of-range-scalar records fail verification."""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            priv = root / "k.pem"
            pub = root / "k.pub.bin"
            otp = root / "k.otp.bin"
            rc = prov.main(
                [
                    "provision",
                    "--priv-pem",
                    str(priv),
                    "--pubkey-bin",
                    str(pub),
                    "--otp-bin",
                    str(otp),
                    "--key-id",
                    str(TEST_KEY_ID),
                ]
            )
            _expect_eq(rc, 0)
            good = bytearray(otp.read_bytes())
            pub_bytes = pub.read_bytes()
            _expect_eq(stat.S_IMODE(priv.stat().st_mode), prov.SECRET_FILE_MODE)
            _expect_eq(stat.S_IMODE(otp.stat().st_mode), prov.SECRET_FILE_MODE)

            info = prov.verify_otp_record(bytes(good), expected_pubkey65=pub_bytes)
            _expect_eq(info["key_id"], TEST_KEY_ID)

            for blank in (b"\xff" * 64, b"\x00" * 64):
                _expect_nonzero_exit(lambda b=blank: prov.verify_otp_record(b))

            tampered = bytearray(good)
            tampered[20] ^= 0x01
            _expect_nonzero_exit(lambda: prov.verify_otp_record(bytes(tampered)))

            bad_scalar = bytearray(good)
            bad_scalar[16:48] = prov.P256_ORDER.to_bytes(32, "big")
            new_crc = zlib.crc32(bytes(bad_scalar[:60])) & 0xFFFFFFFF
            bad_scalar[60:64] = struct.pack("<I", new_crc)
            _expect_nonzero_exit(lambda: prov.verify_otp_record(bytes(bad_scalar)))

            other_pub = bytearray(pub_bytes)
            other_pub[1] ^= 0xFF
            _expect_nonzero_exit(
                lambda: prov.verify_otp_record(bytes(good), expected_pubkey65=bytes(other_pub))
            )

    def test_dev_c_header_carries_prod_guard_and_dev_flag(self) -> None:
        """Emitted dev C header includes production error guard and dev_only flag."""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            priv = root / "k.pem"
            hdr = root / "dev_key.h"
            rc = prov.main(
                [
                    "provision",
                    "--priv-pem",
                    str(priv),
                    "--dev-key-c",
                    str(hdr),
                ]
            )
            _expect_eq(rc, 0)
            text = hdr.read_text(encoding="ascii")
            _expect("#ifdef RA8_PRODUCTION_BUILD" in text, "missing production build guard")
            _expect("#ifdef RA8_DFU_ENC_DEV_KEY_OPT_IN" in text, "missing dev opt-in guard")
            _expect("0x80000001U" in text, "missing dev_only flag bit")
            _expect_eq(stat.S_IMODE(hdr.stat().st_mode), prov.SECRET_FILE_MODE)

    def test_wire_format_golden_vector_matches_bootloader_crc(self) -> None:
        """Sealed record bytes and IEEE CRC32 match the Zig/C bootloader golden vector."""
        scalar = bytes(
            [
                0x3B,
                0x11,
                0x42,
                0x55,
                0x7A,
                0x89,
                0x01,
                0xCE,
                0x44,
                0x22,
                0x99,
                0x10,
                0xAB,
                0xCD,
                0xEF,
                0x01,
                0x12,
                0x34,
                0x56,
                0x78,
                0x9A,
                0xBC,
                0xDE,
                0xF0,
                0xFE,
                0xDC,
                0xBA,
                0x98,
                0x76,
                0x54,
                0x32,
                0x10,
            ]
        )
        fp12 = bytes([0x10, 0x21, 0x32, 0x43, 0x54, 0x65, 0x76, 0x87, 0x98, 0xA9, 0xBA, 0xCB])
        body = (
            struct.pack(
                "<4I", prov.RECORD_MAGIC, prov.RECORD_VERSION, prov.FLAG_ECIES_P256, GOLDEN_KEY_ID
            )
            + scalar
            + fp12
        )
        crc = zlib.crc32(body) & 0xFFFFFFFF
        _expect_eq(crc, GOLDEN_CRC32)
        rec = body + struct.pack("<I", crc)
        info = prov.verify_otp_record(rec)
        _expect_eq(info["key_id"], GOLDEN_KEY_ID)
        _expect_eq(info["crc32"], GOLDEN_CRC32)

    def test_symlink_refusal_and_atomic_force_overwrite(self) -> None:
        """Symlinks (live or dangling) are rejected even with --force; atomic overwrite works."""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            victim = root / "victim.txt"
            victim.write_text("KEEP-ME\n", encoding="ascii")
            live_link = root / "live_priv.pem"
            live_link.symlink_to(victim)
            dangling_link = root / "dangling_otp.bin"
            dangling_link.symlink_to(root / "nonexistent_target.bin")

            _expect_nonzero_exit(lambda: prov.main(["provision", "--priv-pem", str(live_link)]))
            _expect_nonzero_exit(
                lambda: prov.main(["provision", "--priv-pem", str(live_link), "--force"])
            )
            _expect_eq(victim.read_text(encoding="ascii"), "KEEP-ME\n")

            real_priv = root / "real.pem"
            _expect_nonzero_exit(
                lambda: prov.main(
                    [
                        "provision",
                        "--priv-pem",
                        str(real_priv),
                        "--otp-bin",
                        str(dangling_link),
                        "--force",
                    ]
                )
            )
            _expect(not (root / "nonexistent_target.bin").exists(), "dangling target created")

            # Atomic --force overwrite keeps 0600 mode and leaves zero temp files.
            otp_file = root / "real.otp.bin"
            _expect_eq(
                prov.main(
                    [
                        "provision",
                        "--priv-pem",
                        str(real_priv),
                        "--otp-bin",
                        str(otp_file),
                        "--force",
                    ]
                ),
                0,
            )
            _expect_eq(stat.S_IMODE(otp_file.stat().st_mode), prov.SECRET_FILE_MODE)
            leftovers = [f.name for f in root.iterdir() if ".tmp." in f.name]
            _expect_eq(leftovers, [])

    def test_render_ihex_crosses_64k_boundary_and_rejects_overflow(self) -> None:
        """render_ihex emits a new ELA record across 64 KiB boundaries and rejects overflow."""
        payload = bytes(range(32))
        text = prov.render_ihex(payload, 0x02E0FFF0)
        lines = text.splitlines()
        ela_lines = [line for line in lines if line.startswith(":02000004")]
        _expect_eq(len(ela_lines), 2)
        _expect(ela_lines[0].startswith(":0200000402E0"), "missing initial ELA 0x02E0")
        _expect(ela_lines[1].startswith(":0200000402E1"), "missing crossed ELA 0x02E1")
        _expect(any(line.startswith(":10FFF000") for line in lines), "missing 0xFFF0 data row")
        _expect(any(line.startswith(":10000000") for line in lines), "missing 0x0000 data row")

        _expect_nonzero_exit(lambda: prov.render_ihex(b"\x01", -1))
        _expect_nonzero_exit(lambda: prov.render_ihex(b"\x01\x02", 0xFFFFFFFF))

    def test_mutually_exclusive_flags_and_missing_verify_files(self) -> None:
        """Mutually exclusive key flags and missing verify-record inputs fail cleanly."""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            p1 = root / "a.pem"
            p2 = root / "b.pem"
            _expect_eq(prov.main(["provision", "--priv-pem", str(p1)]), 0)
            _expect_nonzero_exit(
                lambda: prov.main(
                    [
                        "provision",
                        "--priv-pem",
                        str(p2),
                        "--existing-priv-pem",
                        str(p1),
                    ]
                )
            )
            _expect_nonzero_exit(
                lambda: prov.main(["verify-record", "--otp-bin", str(root / "missing.bin")])
            )


if __name__ == "__main__":
    unittest.main()
