#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
r"""Provision a NIST P-256 device image-decryption key for the encrypted DFU bootloader.

Generates a fresh NIST P-256 (secp256r1) device decryption keypair (or loads an
existing P-256 private key PEM), validates strict curve-order bounds (1 <= d < n),
and emits:

  - Public key PEM and/or raw 65-byte uncompressed SEC1 point (0x04 || X || Y)
    for host image-encryption tooling.
  - Provisionable 64-byte CRC32-sealed Extra-MRAM / OTP binary record
    (matching ``ra8_dfu_enc_key_record_t`` in ``libs/security/ra8_rot/src/internal/enc_key.zig``)
    and/or Intel HEX targeting General Purpose OTP ``0x02E076A0``.
  - Optional opt-in development C header (guarded by ``RA8_DFU_ENC_DEV_KEY_OPT_IN``
    and stamped with ``k_ra8_dfu_enc_flag_dev_only``).

Security invariants:
  - Private-key artifacts (``--priv-pem``, ``--otp-bin``, ``--otp-hex``,
    ``--dev-key-c``) are created with mode ``0600`` atomically and never printed
    to stdout.
  - Existing private-key output files are never overwritten unless ``--force``
    is passed explicitly.
  - Uses only Python standard library modules plus the system ``openssl`` CLI
    (zero third-party Python dependencies).

Commands::

    dfu_enc_key_provision.py provision --priv-pem dev.pem --pubkey-pem dev.pub.pem \
        --pubkey-bin dev.pub.bin --otp-bin dev.otp.bin --otp-hex dev.otp.hex
    dfu_enc_key_provision.py verify-record --otp-bin dev.otp.bin [--pubkey-bin dev.pub.bin]
    dfu_enc_key_provision.py selftest
"""

from __future__ import annotations

import argparse
import hashlib
import os
import shutil
import stat
import struct
import subprocess
import sys
import tempfile
import zlib
from pathlib import Path
from typing import NoReturn

# Mirrors libs/security/ra8_rot/src/internal/enc_key.zig.
RECORD_MAGIC = 0x5238444B  # "R8DK"
RECORD_VERSION = 1
FLAG_ECIES_P256 = 0x00000001
FLAG_DEV_ONLY = 0x80000000
FLAG_VALID_MASK = FLAG_ECIES_P256 | FLAG_DEV_ONLY

PRIVKEY_BYTES = 32
PUBKEY_BYTES = 65
FINGERPRINT_BYTES = 12
RECORD_CRC_SPAN = 60
RECORD_BYTES = 64
# HUM Ch 59.7.4.5 Table 59.15 p 3593 / Ch 7.2.25 p 297: General Purpose OTP
# spans 0x02E0_76A0..0x02E0_76FF (96 B); the 64 B key record occupies 0x02E0_76A0..0x02E0_76DF.
EXTRA_MRAM_ADDR = 0x02E076A0

# NIST P-256 (secp256r1) group order n (FIPS 186-4 / SEC2 v2 Sec 2.4.2).
P256_ORDER = 0xFFFFFFFF00000000FFFFFFFFFFFFFFFFBCE6FAADA7179E84F3B9CAC2FC632551

# ASN.1 DER tags and NIST P-256 OID (1.2.840.10045.3.1.7).
DER_SEQUENCE_TAG = 0x30
DER_INTEGER_TAG = 0x02
DER_OCTET_STRING_TAG = 0x04
DER_SHORT_LEN_LIMIT = 0x80
DER_LONG_FORM_1B = 0x81
DER_SEC1_MIN_BYTES = 8
EC_UNCOMPRESSED_TAG = 0x04
P256_OID_DER = bytes.fromhex("06082a8648ce3d030107")
U32_MAX = 0xFFFFFFFF
ADDR_32BIT_LIMIT = 0x100000000
IHEX_SEG_SIZE = 0x10000
IHEX_ROW_BYTES = 16
SELFTEST_KEY_ID = 7

SECRET_FILE_MODE = 0o600
PUBLIC_FILE_MODE = 0o644
_OPENSSL = shutil.which("openssl")


def _fail(message: str) -> NoReturn:
    """Print ``message`` to stderr and exit non-zero without a traceback."""
    sys.stderr.write(f"dfu_enc_key_provision.py: {message}\n")
    raise SystemExit(1)


def _openssl(args: list[str], stdin: bytes | None = None) -> bytes:
    """Execute openssl with fixed arguments and return stdout bytes."""
    if _OPENSSL is None:
        _fail("openssl not found on PATH")
    proc = subprocess.run(  # noqa: S603 -- resolved OpenSSL and fixed option vocabulary
        [_OPENSSL, *args],
        input=stdin,
        capture_output=True,
        check=False,
    )
    if proc.returncode != 0:
        sys.stderr.write(proc.stderr.decode(errors="replace"))
        _fail(f"openssl {args[0]} failed (exit {proc.returncode})")
    return proc.stdout


def _write_bytes_atomic(
    path: Path,
    data: bytes,
    *,
    mode: int,
    force: bool = True,
    kind: str = "output",
) -> None:
    """Atomically write ``data`` to ``path`` without ever following a symlink."""
    if path.is_symlink():
        _fail(f"refusing to write {kind} file through symlink: {path}")
    if path.exists() and not force:
        _fail(f"refusing to overwrite existing {kind} file: {path} (pass --force to overwrite)")
    path.parent.mkdir(parents=True, exist_ok=True)
    flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_NOFOLLOW", 0)
    tmp_path = path.parent / f".{path.name}.tmp.{os.getpid()}.{os.urandom(6).hex()}"
    fd = os.open(str(tmp_path), flags, mode)
    try:
        try:
            os.fchmod(fd, mode)
            view = memoryview(data)
            written = 0
            while written < len(view):
                n = os.write(fd, view[written:])
                if n <= 0:
                    _fail(f"short write while writing {path}")
                written += n
            os.fsync(fd)
        finally:
            os.close(fd)
        if path.is_symlink():
            _fail(f"refusing to replace symlink {kind} file: {path}")
        if path.exists() and not force:
            _fail(f"refusing to overwrite existing {kind} file: {path} (pass --force to overwrite)")
        tmp_path.replace(path)
    except BaseException:
        tmp_path.unlink(missing_ok=True)
        raise


def _write_secret_bytes(path: Path, data: bytes, *, force: bool = False) -> None:
    """Write private key material atomically with strict 0600 permissions."""
    _write_bytes_atomic(path, data, mode=SECRET_FILE_MODE, force=force, kind="secret")


def validate_p256_scalar(scalar: bytes) -> None:
    """Validate that ``scalar`` is a 32-byte big-endian integer in [1, n - 1]."""
    if len(scalar) != PRIVKEY_BYTES:
        _fail(f"P-256 private scalar must be {PRIVKEY_BYTES} bytes, got {len(scalar)}")
    if scalar == b"\x00" * PRIVKEY_BYTES or scalar == b"\xff" * PRIVKEY_BYTES:
        _fail("P-256 private scalar is degenerate (all-zero or all-0xFF)")
    value = int.from_bytes(scalar, "big")
    if value < 1 or value >= P256_ORDER:
        _fail("P-256 private scalar is outside [1, n - 1]")


def _extract_sec1_scalar(der: bytes) -> bytes:
    """Parse RFC 5915 SEC1 ECPrivateKey DER and return the 32-byte scalar."""
    if len(der) < DER_SEC1_MIN_BYTES or der[0] != DER_SEQUENCE_TAG:
        _fail("malformed SEC1 EC private key DER (expected SEQUENCE)")
    pos = 2 if der[1] < DER_SHORT_LEN_LIMIT else (3 if der[1] == DER_LONG_FORM_1B else -1)
    if pos < 0 or pos + 5 > len(der):
        _fail("unsupported DER SEQUENCE length in EC private key")
    # version INTEGER == 1
    if der[pos] != DER_INTEGER_TAG or der[pos + 1] != 1 or der[pos + 2] != 1:
        _fail("unexpected SEC1 EC private key version (expected 1)")
    pos += 3
    if pos + 2 > len(der) or der[pos] != DER_OCTET_STRING_TAG:
        _fail("missing privateKey OCTET STRING in SEC1 EC private key")
    slen = der[pos + 1]
    pos += 2
    if slen == 0 or slen > PRIVKEY_BYTES or pos + slen > len(der):
        _fail(f"invalid P-256 private scalar length in DER: {slen}")
    raw = der[pos : pos + slen]
    scalar = raw.rjust(PRIVKEY_BYTES, b"\x00")
    validate_p256_scalar(scalar)
    return scalar


def extract_keypair_from_pem(priv_pem_path: Path) -> tuple[bytes, bytes, bytes]:
    """Return ``(scalar32, pubkey65, pubkey_pem)`` from a P-256 private key PEM."""
    spki_der = _openssl(["ec", "-in", str(priv_pem_path), "-pubout", "-outform", "DER"])
    if P256_OID_DER not in spki_der:
        _fail("input key is not on NIST P-256 (prime256v1 / secp256r1)")
    pubkey65 = spki_der[-PUBKEY_BYTES:]
    if len(pubkey65) != PUBKEY_BYTES or pubkey65[0] != EC_UNCOMPRESSED_TAG:
        _fail("failed to extract 65-byte uncompressed P-256 public key")
    sec1_der = _openssl(["ec", "-in", str(priv_pem_path), "-outform", "DER"])
    scalar32 = _extract_sec1_scalar(sec1_der)
    pubkey_pem = _openssl(["ec", "-in", str(priv_pem_path), "-pubout"])
    return scalar32, pubkey65, pubkey_pem


def generate_p256_key_pem() -> bytes:
    """Generate a fresh NIST P-256 private key PEM via openssl."""
    return _openssl(["ecparam", "-name", "prime256v1", "-genkey", "-noout"])


def pubkey_fingerprint(pubkey65: bytes) -> bytes:
    """Return the full 32-byte SHA-256 digest of the uncompressed public key."""
    if len(pubkey65) != PUBKEY_BYTES or pubkey65[0] != EC_UNCOMPRESSED_TAG:
        _fail("expected 65-byte uncompressed P-256 public key (0x04 || X || Y)")
    return hashlib.sha256(pubkey65).digest()


def build_otp_record(
    key_id: int,
    flags: int,
    scalar32: bytes,
    pubkey65: bytes,
) -> bytes:
    """Pack and CRC32-seal a 64-byte ``ra8_dfu_enc_key_record_t`` binary blob."""
    if not (0 <= key_id <= U32_MAX):
        _fail(f"key_id out of uint32 range: {key_id}")
    if (flags & ~FLAG_VALID_MASK) != 0 or (flags & FLAG_ECIES_P256) == 0:
        _fail(f"invalid record flags: 0x{flags:08X}")
    validate_p256_scalar(scalar32)
    fp12 = pubkey_fingerprint(pubkey65)[:FINGERPRINT_BYTES]
    body = struct.pack("<4I", RECORD_MAGIC, RECORD_VERSION, flags, key_id) + scalar32 + fp12
    if len(body) != RECORD_CRC_SPAN:
        _fail(f"internal layout error: body length {len(body)} != {RECORD_CRC_SPAN}")
    crc = zlib.crc32(body) & 0xFFFFFFFF
    record = body + struct.pack("<I", crc)
    if len(record) != RECORD_BYTES:
        _fail(f"internal layout error: record length {len(record)} != {RECORD_BYTES}")
    return record


def verify_otp_record(record: bytes, expected_pubkey65: bytes | None = None) -> dict[str, object]:
    """Validate a 64-byte OTP record; return parsed non-secret metadata."""
    if len(record) != RECORD_BYTES:
        _fail(f"OTP record must be exactly {RECORD_BYTES} bytes, got {len(record)}")
    if record == b"\xff" * RECORD_BYTES or record == b"\x00" * RECORD_BYTES:
        _fail("OTP record is blank/unprovisioned (all-0xFF or all-0x00)")
    magic, version, flags, key_id = struct.unpack("<4I", record[:16])
    if magic != RECORD_MAGIC:
        _fail(f"invalid record magic 0x{magic:08X} (expected 0x{RECORD_MAGIC:08X})")
    if version != RECORD_VERSION:
        _fail(f"unsupported record version {version} (expected {RECORD_VERSION})")
    if (flags & ~FLAG_VALID_MASK) != 0 or (flags & FLAG_ECIES_P256) == 0:
        _fail(f"invalid record flags 0x{flags:08X}")
    stored_crc = struct.unpack("<I", record[RECORD_CRC_SPAN:RECORD_BYTES])[0]
    computed_crc = zlib.crc32(record[:RECORD_CRC_SPAN]) & 0xFFFFFFFF
    if stored_crc != computed_crc:
        _fail(f"CRC32 mismatch: stored 0x{stored_crc:08X}, computed 0x{computed_crc:08X}")
    scalar32 = record[16 : 16 + PRIVKEY_BYTES]
    validate_p256_scalar(scalar32)
    fp12 = record[48 : 48 + FINGERPRINT_BYTES]
    if expected_pubkey65 is not None:
        want_fp12 = pubkey_fingerprint(expected_pubkey65)[:FINGERPRINT_BYTES]
        if fp12 != want_fp12:
            _fail(
                f"public-key fingerprint mismatch: record={fp12.hex()} expected={want_fp12.hex()}"
            )
    return {
        "magic": magic,
        "version": version,
        "flags": flags,
        "key_id": key_id,
        "fingerprint12": fp12.hex(),
        "crc32": stored_crc,
    }


def render_ihex(data: bytes, base_addr: int) -> str:
    """Emit Intel HEX placing ``data`` at 32-bit absolute address ``base_addr``."""
    if base_addr < 0 or base_addr + len(data) > ADDR_32BIT_LIMIT:
        _fail(f"Intel HEX address range out of 32-bit bounds: 0x{base_addr:X} + {len(data)}")
    lines: list[str] = []
    cur_hi: int | None = None
    off = 0
    while off < len(data) or cur_hi is None:
        abs_addr = base_addr + off
        hi = (abs_addr >> 16) & 0xFFFF
        if hi != cur_hi:
            ela = bytes([2, 0, 0, 4, (hi >> 8) & 0xFF, hi & 0xFF])
            lines.append(":" + ela.hex().upper() + f"{((-sum(ela)) & 0xFF):02X}")
            cur_hi = hi
        if off >= len(data):
            break
        lo = abs_addr & 0xFFFF
        span = min(IHEX_ROW_BYTES, len(data) - off, IHEX_SEG_SIZE - lo)
        chunk = data[off : off + span]
        rec = bytes([len(chunk), (lo >> 8) & 0xFF, lo & 0xFF, 0]) + chunk
        lines.append(":" + rec.hex().upper() + f"{((-sum(rec)) & 0xFF):02X}")
        off += span
    lines.append(":00000001FF")
    return "\n".join(lines) + "\n"


def render_dev_c_header(record: bytes, pubkey_sha256_hex: str) -> str:
    """Render an opt-in development-only C header carrying a sealed key record."""
    if len(record) != RECORD_BYTES:
        _fail("record length mismatch while rendering C header")
    magic, version, flags, key_id = struct.unpack("<4I", record[:16])
    scalar = record[16:48]
    fp12 = record[48:60]
    crc = struct.unpack("<I", record[60:64])[0]
    scalar_rows = "\n".join(
        "    " + ", ".join(f"0x{b:02X}U" for b in scalar[i : i + 8]) + ","
        for i in range(0, PRIVKEY_BYTES, 8)
    )
    fp_row = "    " + ", ".join(f"0x{b:02X}U" for b in fp12) + ","
    return (
        "/* DEVELOPMENT BENCH KEY ONLY -- DO NOT COMMIT TO GIT OR SHIP IN PRODUCTION.\n"
        f" * Public-key SHA-256 fingerprint: {pubkey_sha256_hex}\n"
        " */\n"
        "#pragma once\n\n"
        "#ifdef RA8_PRODUCTION_BUILD\n"
        '#error "Development DFU decryption key header must never be included in production"\n'
        "#endif\n\n"
        "#ifdef RA8_DFU_ENC_DEV_KEY_OPT_IN\n"
        '#include "ra8_dfu_enc_key.h"\n\n'
        "static const ra8_dfu_enc_key_record_t k_ra8_dfu_enc_dev_key_record = {\n"
        f"  .magic   = 0x{magic:08X}U,\n"
        f"  .version = 0x{version:08X}U,\n"
        f"  .flags   = 0x{flags:08X}U,\n"
        f"  .key_id  = 0x{key_id:08X}U,\n"
        "  .priv_scalar = {\n"
        f"{scalar_rows}\n"
        "  },\n"
        "  .pub_fingerprint = {\n"
        f"{fp_row}\n"
        "  },\n"
        f"  .crc32 = 0x{crc:08X}U,\n"
        "};\n"
        "#endif /* RA8_DFU_ENC_DEV_KEY_OPT_IN */\n"
    )


def cmd_provision(args: argparse.Namespace) -> int:
    """Generate or load a P-256 device keypair and emit provisioning artifacts."""
    if args.existing_priv_pem and args.priv_pem:
        _fail("--priv-pem and --existing-priv-pem are mutually exclusive")
    if args.existing_priv_pem:
        priv_path = Path(args.existing_priv_pem)
        if not priv_path.is_file():
            _fail(f"existing private key PEM not found: {priv_path}")
    else:
        if not args.priv_pem:
            _fail("either --priv-pem (generate new) or --existing-priv-pem is required")
        priv_path = Path(args.priv_pem)
        pem = generate_p256_key_pem()
        _write_secret_bytes(priv_path, pem, force=args.force)

    scalar32, pubkey65, pubkey_pem = extract_keypair_from_pem(priv_path)
    full_fp = pubkey_fingerprint(pubkey65).hex()
    flags = FLAG_ECIES_P256 | (FLAG_DEV_ONLY if args.dev_key else 0)
    otp_record = build_otp_record(args.key_id, flags, scalar32, pubkey65)

    if args.pubkey_pem:
        _write_bytes_atomic(Path(args.pubkey_pem), pubkey_pem, mode=PUBLIC_FILE_MODE, kind="public")
    if args.pubkey_bin:
        _write_bytes_atomic(Path(args.pubkey_bin), pubkey65, mode=PUBLIC_FILE_MODE, kind="public")
    if args.otp_bin:
        _write_secret_bytes(Path(args.otp_bin), otp_record, force=args.force)
    if args.otp_hex:
        hex_bytes = render_ihex(otp_record, args.otp_addr).encode("ascii")
        _write_secret_bytes(Path(args.otp_hex), hex_bytes, force=args.force)
    if args.dev_key_c:
        dev_flags = FLAG_ECIES_P256 | FLAG_DEV_ONLY
        dev_record = build_otp_record(args.key_id, dev_flags, scalar32, pubkey65)
        hdr = render_dev_c_header(dev_record, full_fp).encode("ascii")
        _write_secret_bytes(Path(args.dev_key_c), hdr, force=args.force)

    sys.stdout.write(
        f"provisioned DFU decryption key_id={args.key_id} "
        f"flags=0x{flags:08X} pubkey_sha256={full_fp}\n"
    )
    return 0


def cmd_verify_record(args: argparse.Namespace) -> int:
    """Validate an OTP binary record and optionally match it to a public key."""
    otp_path = Path(args.otp_bin)
    if not otp_path.is_file():
        _fail(f"OTP record binary not found: {otp_path}")
    rec = otp_path.read_bytes()
    expected_pub: bytes | None = None
    if args.pubkey_bin:
        pub_path = Path(args.pubkey_bin)
        if not pub_path.is_file():
            _fail(f"public key binary not found: {pub_path}")
        expected_pub = pub_path.read_bytes()
    info = verify_otp_record(rec, expected_pubkey65=expected_pub)
    sys.stdout.write(
        f"OK: magic=0x{info['magic']:08X} version={info['version']} "
        f"key_id={info['key_id']} flags=0x{info['flags']:08X} "
        f"fp12={info['fingerprint12']} crc32=0x{info['crc32']:08X}\n"
    )
    return 0


def _require(cond: bool, what: str) -> None:
    """Fail closed during selftest when ``cond`` does not hold."""
    if not cond:
        _fail(f"selftest FAILED: {what}")


def cmd_selftest(_args: argparse.Namespace) -> int:
    """Run an isolated end-to-end provisioning + validation round-trip self-test."""
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        priv_pem = root / "dev_priv.pem"
        pub_pem = root / "dev_pub.pem"
        pub_bin = root / "dev_pub.bin"
        otp_bin = root / "dev_otp.bin"
        otp_hex = root / "dev_otp.hex"
        dev_hdr = root / "dev_key.h"

        ns = argparse.Namespace(
            priv_pem=str(priv_pem),
            existing_priv_pem=None,
            pubkey_pem=str(pub_pem),
            pubkey_bin=str(pub_bin),
            otp_bin=str(otp_bin),
            otp_hex=str(otp_hex),
            dev_key_c=str(dev_hdr),
            key_id=SELFTEST_KEY_ID,
            dev_key=False,
            otp_addr=EXTRA_MRAM_ADDR,
            force=False,
        )
        _require(cmd_provision(ns) == 0, "provision exit status")

        for secret_file in (priv_pem, otp_bin, otp_hex, dev_hdr):
            mode = stat.S_IMODE(secret_file.stat().st_mode)
            _require(mode == SECRET_FILE_MODE, f"{secret_file.name} mode 0600 (got {oct(mode)})")

        pub_bytes = pub_bin.read_bytes()
        rec_bytes = otp_bin.read_bytes()
        _require(len(pub_bytes) == PUBKEY_BYTES and pub_bytes[0] == EC_UNCOMPRESSED_TAG, "pubkey")
        _require(len(rec_bytes) == RECORD_BYTES, "record length")
        info = verify_otp_record(rec_bytes, expected_pubkey65=pub_bytes)
        _require(info["key_id"] == SELFTEST_KEY_ID, "key_id round-trip")
        _require(info["flags"] == FLAG_ECIES_P256, "flags round-trip")

        # Re-deriving from the existing PEM must yield identical public key and record.
        otp_bin_2 = root / "dev_otp_2.bin"
        ns2 = argparse.Namespace(
            priv_pem=None,
            existing_priv_pem=str(priv_pem),
            pubkey_pem=None,
            pubkey_bin=None,
            otp_bin=str(otp_bin_2),
            otp_hex=None,
            dev_key_c=None,
            key_id=SELFTEST_KEY_ID,
            dev_key=False,
            otp_addr=EXTRA_MRAM_ADDR,
            force=False,
        )
        _require(cmd_provision(ns2) == 0, "existing-key provision")
        _require(otp_bin_2.read_bytes() == rec_bytes, "deterministic record re-derivation")

        hex_text = otp_hex.read_text(encoding="ascii")
        _require(hex_text.startswith(":0200000402E018\n"), "Intel HEX ELA for 0x02E0xxxx")
        _require("\n:1076A000" in hex_text, "Intel HEX base offset for GP-OTP 0x02E076A0")
        _require(hex_text.endswith(":00000001FF\n"), "Intel HEX EOF")

    sys.stdout.write("dfu_enc_key_provision.py selftest: PASS\n")
    return 0


def main(argv: list[str] | None = None) -> int:
    """Parse CLI arguments and dispatch to the selected subcommand."""
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = parser.add_subparsers(dest="cmd", required=True)

    prov = sub.add_parser("provision", help="generate/load P-256 key and emit OTP record")
    prov.add_argument("--priv-pem", help="output path for newly generated P-256 private key PEM")
    prov.add_argument("--existing-priv-pem", help="existing P-256 private key PEM to provision")
    prov.add_argument("--pubkey-pem", help="output path for public key PEM")
    prov.add_argument("--pubkey-bin", help="output path for 65-byte uncompressed public key")
    prov.add_argument("--otp-bin", help="output path for 64-byte sealed Extra-MRAM OTP record")
    prov.add_argument("--otp-hex", help="output path for Intel HEX targeting Extra-MRAM OTP")
    prov.add_argument("--dev-key-c", help="output path for opt-in development C header")
    prov.add_argument("--key-id", type=int, default=1, help="uint32 key identifier (default: 1)")
    prov.add_argument(
        "--dev-key",
        action="store_true",
        help="mark emitted OTP record with k_ra8_dfu_enc_flag_dev_only",
    )
    prov.add_argument(
        "--otp-addr",
        type=lambda s: int(s, 0),
        default=EXTRA_MRAM_ADDR,
        help=f"Extra-MRAM base address for --otp-hex (default: 0x{EXTRA_MRAM_ADDR:08X})",
    )
    prov.add_argument(
        "--force",
        action="store_true",
        help="allow overwriting existing secret output files",
    )
    prov.set_defaults(func=cmd_provision)

    ver = sub.add_parser("verify-record", help="validate a 64-byte sealed OTP key record")
    ver.add_argument("--otp-bin", required=True, help="64-byte OTP record binary to verify")
    ver.add_argument("--pubkey-bin", help="optional 65-byte uncompressed pubkey to match against")
    ver.set_defaults(func=cmd_verify_record)

    st = sub.add_parser("selftest", help="run provisioning and verification round-trip self-test")
    st.set_defaults(func=cmd_selftest)

    args = parser.parse_args(argv)
    return int(args.func(args))


if __name__ == "__main__":
    sys.exit(main())
