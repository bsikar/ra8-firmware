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


if __name__ == "__main__":
    unittest.main()
