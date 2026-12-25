#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
r"""Encrypt and decrypt RA8 DFU / Secure-Boot images using ECIES-P256 + AES-128-CTR.

Implements the canonical encrypted image wire format documented in
``docs/ENCRYPTED_DFU_BOOTLOADER.md``:

  - Plaintext signed image (unchanged)::

        [ plaintext_body (body_len B) ] [ ROT1 trailer (116 B) ]

  - Encrypted signed image::

        [ ciphertext_body (body_len B) ] [ R8EN envelope (148 B) ] [ ROT1 trailer (116 B) ]

The ``ROT1`` ECDSA-P256 signature always remains over the plaintext image body
so the bootloader verifies the exact bytes it will execute in SRAM. The
148-byte ``R8EN`` encryption envelope carries its own HMAC-SHA256 tag over all
envelope metadata, the ephemeral NIST P-256 public key, the 16-byte AES-128-CTR
nonce/IV, and the wrapped 128-bit content key, so wrong-key or tampered-envelope
attempts fail fast before any SRAM copy or decryption begins.

Zero third-party Python dependencies: uses only the Python standard library and
the system ``openssl`` CLI.

Commands::

    dfu_image_encrypt.py encrypt --in signed.bin --out enc.bin \
        --pubkey dev.pub.pem --signed
    dfu_image_encrypt.py decrypt --in enc.bin --out dec.bin \
        --priv-pem dev.pem --signed [--rot-pubkey-pem rot.pub.pem]
    dfu_image_encrypt.py selftest
"""

from __future__ import annotations

import argparse
import base64
import hashlib
import hmac
import os
import shutil
import struct
import subprocess
import sys
import tempfile
from dataclasses import dataclass
from pathlib import Path
from typing import NoReturn

# Canonical R8EN envelope layout constants (mirror docs/ENCRYPTED_DFU_BOOTLOADER.md).
ENVELOPE_MAGIC = 0x5238454E  # "R8EN"
ENVELOPE_VERSION = 1
ENVELOPE_FLAG_ECIES_P256_AES128_CTR = 0x00000001
ENVELOPE_FLAG_VALID_MASK = ENVELOPE_FLAG_ECIES_P256_AES128_CTR

ENVELOPE_HDR_BYTES = 16  # magic, version, flags, body_len (4 x u32le)
PUBKEY_BYTES = 65  # 0x04 || X(32) || Y(32)
PUBKEY_RAW_XY_BYTES = 64  # X(32) || Y(32)
PRIVKEY_BYTES = 32
SHARED_SECRET_BYTES = 32
RESERVED_BYTES = 3
AES_KEY_BYTES = 16
NONCE_RANDOM_BYTES = 12
NONCE_COUNTER_BYTES = 4
NONCE_IV_BYTES = NONCE_RANDOM_BYTES + NONCE_COUNTER_BYTES  # 16
WRAPPED_KEY_BYTES = 16
MAC_KEY_BYTES = 32
MAC_TAG_BYTES = 32

ENVELOPE_PUBKEY_OFF = ENVELOPE_HDR_BYTES  # 16
ENVELOPE_RESERVED_OFF = ENVELOPE_PUBKEY_OFF + PUBKEY_BYTES  # 81
ENVELOPE_NONCE_OFF = ENVELOPE_RESERVED_OFF + RESERVED_BYTES  # 84
ENVELOPE_WRAPPED_KEY_OFF = ENVELOPE_NONCE_OFF + NONCE_IV_BYTES  # 100
ENVELOPE_MAC_SPAN = ENVELOPE_WRAPPED_KEY_OFF + WRAPPED_KEY_BYTES  # 116
ENVELOPE_BYTES = ENVELOPE_MAC_SPAN + MAC_TAG_BYTES  # 148

# HKDF-SHA256 derivation parameters (RFC 5869).
HKDF_INFO = b"ra8-dfu-ecies-p256-v1"
HKDF_HASH_BYTES = 32
HKDF_OKM_BYTES = AES_KEY_BYTES + MAC_KEY_BYTES  # 48

# Mirrors libs/security/ra8_rot/src/internal/rot.zig and scripts/secrets/rot_sign.py.
ROT_MAGIC = 0x524F5431  # "ROT1"
ROT_VERSION = 1
ROT_HDR_BYTES = 20
ROT_DIGEST_BYTES = 32
ROT_SIG_BYTES = 64
ROT_TRAILER_BYTES = ROT_HDR_BYTES + ROT_DIGEST_BYTES + ROT_SIG_BYTES  # 116
BODY_MAX = 0x00100000  # 1 MiB (k_ra8_rot_body_max)

# NIST P-256 (secp256r1 / prime256v1) domain parameters (FIPS 186-4 / SEC2 v2 Sec 2.4.2).
P256_P = 0xFFFFFFFF00000001000000000000000000000000FFFFFFFFFFFFFFFFFFFFFFFF
P256_A = P256_P - 3
P256_B = 0x5AC635D8AA3A93E7B3EBBD55769886BC651D06B0CC53B0F63BCE3C3E27D2604B
P256_ORDER = 0xFFFFFFFF00000000FFFFFFFFFFFFFFFFBCE6FAADA7179E84F3B9CAC2FC632551

EC_UNCOMPRESSED_TAG = 0x04
DER_SEQUENCE_TAG = 0x30
DER_INTEGER_TAG = 0x02
DER_HIGH_BIT = 0x80
P256_SPKI_PREFIX = bytes.fromhex("3059301306072a8648ce3d020106082a8648ce3d030107034200")
P256_SEC1_PREFIX = bytes.fromhex("30310201010420")
P256_SEC1_SUFFIX = bytes.fromhex("a00a06082a8648ce3d030107")
KEY_WRAP_ZERO_IV = b"\x00" * NONCE_IV_BYTES
NONCE_ZERO_COUNTER = b"\x00" * NONCE_COUNTER_BYTES
MIN_SEED_BYTES = 16
MAX_EPHEM_DERIVE_ATTEMPTS = 256
SECRET_FILE_MODE = 0o600
OUTPUT_FILE_MODE = 0o644
SELFTEST_BODY_BYTES = 128

_OPENSSL = shutil.which("openssl")


@dataclass(frozen=True)
class EnvelopeInfo:
    """Parsed and structurally validated fields of a 148-byte ``R8EN`` envelope."""

    magic: int
    version: int
    flags: int
    body_len: int
    ephem_pubkey: bytes
    nonce_iv: bytes
    wrapped_key: bytes
    mac_tag: bytes


@dataclass(frozen=True)
class EncryptionMaterial:
    """Optional explicit key, nonce, and ephemeral scalar overrides for deterministic tests."""

    k_img: bytes | None = None
    nonce12: bytes | None = None
    ephem_priv_scalar: bytes | None = None


def _fail(message: str) -> NoReturn:
    """Print ``message`` to stderr and exit non-zero without a traceback."""
    sys.stderr.write(f"dfu_image_encrypt.py: {message}\n")
    raise SystemExit(1)


def _write_all(fd: int, data: bytes, label: Path) -> None:
    """Write every byte in ``data`` to ``fd`` or fail closed on short write."""
    view = memoryview(data)
    written = 0
    while written < len(view):
        n = os.write(fd, view[written:])
        if n <= 0:
            _fail(f"short write while writing {label}")
        written += n


def _write_output_atomic(path: Path, data: bytes, *, secret: bool = False) -> None:
    """Atomically write ``data`` to ``path`` without following a symlink."""
    if path.is_symlink():
        _fail(f"refusing to write output through symlink: {path}")
    path.parent.mkdir(parents=True, exist_ok=True)
    mode = SECRET_FILE_MODE if secret else OUTPUT_FILE_MODE
    flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_NOFOLLOW", 0)
    tmp_path = path.parent / f".{path.name}.tmp.{os.getpid()}.{os.urandom(6).hex()}"
    fd = os.open(str(tmp_path), flags, mode)
    try:
        try:
            os.fchmod(fd, mode)
            _write_all(fd, data, path)
            os.fsync(fd)
        finally:
            os.close(fd)
        if path.is_symlink():
            _fail(f"refusing to replace symlink output: {path}")
        tmp_path.replace(path)
    except BaseException:
        tmp_path.unlink(missing_ok=True)
        raise


def _openssl(args: list[str], stdin: bytes | None = None) -> bytes:
    """Execute openssl with fixed arguments and return stdout bytes."""
    if _OPENSSL is None:
        _fail("openssl not found on PATH")
    proc = subprocess.run(  # noqa: S603 -- resolved OpenSSL binary and fixed option vocabulary
        [_OPENSSL, *args],
        input=stdin,
        capture_output=True,
        check=False,
    )
    if proc.returncode != 0:
        sys.stderr.write(proc.stderr.decode(errors="replace"))
        _fail(f"openssl {args[0]} failed (exit {proc.returncode})")
    return proc.stdout


def validate_p256_scalar(scalar: bytes) -> None:
    """Validate that ``scalar`` is a 32-byte big-endian integer in [1, n - 1]."""
    if len(scalar) != PRIVKEY_BYTES:
        _fail(f"P-256 private scalar must be {PRIVKEY_BYTES} bytes, got {len(scalar)}")
    if scalar == b"\x00" * PRIVKEY_BYTES or scalar == b"\xff" * PRIVKEY_BYTES:
        _fail("P-256 private scalar is degenerate (all-zero or all-0xFF)")
    value = int.from_bytes(scalar, "big")
    if value < 1 or value >= P256_ORDER:
        _fail("P-256 private scalar is outside [1, n - 1]")


def validate_p256_pubkey(pubkey65: bytes) -> None:
    """Validate that ``pubkey65`` is a 65-byte uncompressed point on NIST P-256."""
    if len(pubkey65) != PUBKEY_BYTES or pubkey65[0] != EC_UNCOMPRESSED_TAG:
        _fail(f"expected {PUBKEY_BYTES}-byte uncompressed P-256 pubkey (0x04 || X || Y)")
    x = int.from_bytes(pubkey65[1 : 1 + PRIVKEY_BYTES], "big")
    y = int.from_bytes(pubkey65[1 + PRIVKEY_BYTES :], "big")
    if x >= P256_P or y >= P256_P:
        _fail("P-256 public key coordinate out of field range")
    lhs = (y * y) % P256_P
    rhs = (pow(x, 3, P256_P) + P256_A * x + P256_B) % P256_P
    if lhs != rhs:
        _fail("P-256 public key point is not on curve secp256r1")


def pubkey65_to_spki_pem(pubkey65: bytes) -> bytes:
    """Encode a validated 65-byte uncompressed P-256 point as SubjectPublicKeyInfo PEM."""
    validate_p256_pubkey(pubkey65)
    spki_der = P256_SPKI_PREFIX + pubkey65
    b64 = base64.encodebytes(spki_der).decode("ascii")
    return f"-----BEGIN PUBLIC KEY-----\n{b64}-----END PUBLIC KEY-----\n".encode("ascii")


def scalar32_to_priv_pem(scalar32: bytes) -> bytes:
    """Convert a 32-byte big-endian NIST P-256 private scalar into SEC1 PEM via openssl."""
    validate_p256_scalar(scalar32)
    sec1_der = P256_SEC1_PREFIX + scalar32 + P256_SEC1_SUFFIX
    return _openssl(["ec", "-inform", "DER", "-outform", "PEM"], stdin=sec1_der)


def priv_pem_to_pubkey65(priv_pem: bytes) -> bytes:
    """Extract the 65-byte uncompressed P-256 public key from a private key PEM."""
    spki_der = _openssl(["ec", "-pubout", "-outform", "DER"], stdin=priv_pem)
    expected_len = len(P256_SPKI_PREFIX) + PUBKEY_BYTES
    if len(spki_der) != expected_len or not spki_der.startswith(P256_SPKI_PREFIX):
        _fail("private key is not a NIST P-256 (prime256v1) EC key")
    pubkey65 = spki_der[-PUBKEY_BYTES:]
    validate_p256_pubkey(pubkey65)
    return pubkey65


def load_device_pubkey(path: Path) -> bytes:
    """Load and validate a device P-256 public key from PEM, 65-byte raw, or 64-byte raw X||Y."""
    if not path.is_file():
        _fail(f"encryption public key not found: {path}")
    raw = path.read_bytes()
    if not raw:
        _fail(f"encryption public key file is empty: {path}")

    if b"-----BEGIN " in raw:
        if b"PRIVATE KEY" in raw:
            _fail(f"refusing private key passed as --encrypt-pubkey: {path}")
        spki_der = _openssl(["pkey", "-pubin", "-inform", "PEM", "-outform", "DER"], stdin=raw)
        expected_len = len(P256_SPKI_PREFIX) + PUBKEY_BYTES
        if len(spki_der) != expected_len or not spki_der.startswith(P256_SPKI_PREFIX):
            _fail(f"PEM public key is not uncompressed NIST P-256: {path}")
        pubkey65 = spki_der[-PUBKEY_BYTES:]
        validate_p256_pubkey(pubkey65)
        return pubkey65

    if len(raw) == PUBKEY_BYTES:
        validate_p256_pubkey(raw)
        return raw

    if len(raw) == PUBKEY_RAW_XY_BYTES:
        pubkey65 = bytes([EC_UNCOMPRESSED_TAG]) + raw
        validate_p256_pubkey(pubkey65)
        return pubkey65

    _fail(
        f"unsupported public key format in {path} ({len(raw)} bytes; "
        f"expected PEM, {PUBKEY_BYTES}-byte 0x04||X||Y, or {PUBKEY_RAW_XY_BYTES}-byte X||Y)"
    )


def parse_seed_hex(seed_hex: str) -> bytes:
    """Decode a hex ``--enc-seed`` argument into raw seed bytes (>= 16 bytes)."""
    cleaned = seed_hex.strip()
    if cleaned.startswith(("0x", "0X")):
        cleaned = cleaned[2:]
    try:
        raw = bytes.fromhex(cleaned)
    except ValueError:
        _fail("invalid --enc-seed hex string")
    if len(raw) < MIN_SEED_BYTES:
        _fail(f"--enc-seed must provide at least {MIN_SEED_BYTES} bytes ({MIN_SEED_BYTES * 2} hex)")
    return raw


def hkdf_sha256(
    ikm: bytes,
    *,
    salt: bytes = b"",
    info: bytes = HKDF_INFO,
    length: int = HKDF_OKM_BYTES,
) -> bytes:
    """Derive ``length`` bytes via RFC 5869 HKDF-SHA256."""
    if length <= 0 or length > 255 * HKDF_HASH_BYTES:
        _fail(f"invalid HKDF output length: {length}")
    effective_salt = salt or (b"\x00" * HKDF_HASH_BYTES)
    prk = hmac.new(effective_salt, ikm, hashlib.sha256).digest()
    okm = bytearray()
    prev = b""
    counter = 1
    while len(okm) < length:
        prev = hmac.new(prk, prev + info + bytes([counter]), hashlib.sha256).digest()
        okm.extend(prev)
        counter += 1
    return bytes(okm[:length])


def aes128_ctr(key16: bytes, iv16: bytes, data: bytes) -> bytes:
    """Apply NIST SP 800-38A AES-128-CTR to ``data`` via openssl."""
    if len(key16) != AES_KEY_BYTES:
        _fail(f"AES-128 key must be {AES_KEY_BYTES} bytes, got {len(key16)}")
    if len(iv16) != NONCE_IV_BYTES:
        _fail(f"AES-128-CTR IV must be {NONCE_IV_BYTES} bytes, got {len(iv16)}")
    if not data:
        return b""
    out = _openssl(
        ["enc", "-aes-128-ctr", "-K", key16.hex(), "-iv", iv16.hex(), "-nopad"],
        stdin=data,
    )
    if len(out) != len(data):
        _fail(f"AES-128-CTR length mismatch: expected {len(data)}, got {len(out)}")
    return out


def ecdh_p256(priv_pem: bytes, peer_pubkey65: bytes) -> bytes:
    """Compute the 32-byte big-endian NIST P-256 ECDH shared secret Z."""
    peer_pem = pubkey65_to_spki_pem(peer_pubkey65)
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        priv_path = root / "priv.pem"
        peer_path = root / "peer.pem"
        open_flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_NOFOLLOW", 0)
        fd = os.open(str(priv_path), open_flags, SECRET_FILE_MODE)
        try:
            os.fchmod(fd, SECRET_FILE_MODE)
            _write_all(fd, priv_pem, priv_path)
        finally:
            os.close(fd)
        peer_path.write_bytes(peer_pem)
        shared = _openssl(
            ["pkeyutl", "-derive", "-inkey", str(priv_path), "-peerkey", str(peer_path)]
        )
    if len(shared) != SHARED_SECRET_BYTES or shared == b"\x00" * SHARED_SECRET_BYTES:
        _fail(f"invalid P-256 ECDH shared secret (len={len(shared)})")
    return shared


def _derive_seeded_scalar(seed: bytes) -> bytes:
    """Deterministically derive a valid P-256 private scalar in [1, n - 1] from ``seed``."""
    for counter in range(MAX_EPHEM_DERIVE_ATTEMPTS):
        cand = hmac.new(
            seed,
            b"ra8-dfu-enc-seed:ephem:" + counter.to_bytes(4, "big"),
            hashlib.sha256,
        ).digest()
        val = int.from_bytes(cand, "big")
        if 1 <= val < P256_ORDER:
            return cand
    _fail("failed to derive valid P-256 ephemeral scalar from seed")


def _resolve_ephemeral_inputs(
    enc_seed: bytes | None,
    material: EncryptionMaterial | None,
) -> tuple[bytes, bytes, bytes, bytes]:
    """Resolve content key, 16-byte CTR IV, ephemeral private PEM, and ephemeral pubkey."""
    mat = material or EncryptionMaterial()
    if enc_seed is not None:
        resolved_key = (
            mat.k_img
            if mat.k_img is not None
            else hmac.new(enc_seed, b"ra8-dfu-enc-seed:k_img", hashlib.sha256).digest()[
                :AES_KEY_BYTES
            ]
        )
        resolved_nonce12 = (
            mat.nonce12
            if mat.nonce12 is not None
            else hmac.new(enc_seed, b"ra8-dfu-enc-seed:nonce", hashlib.sha256).digest()[
                :NONCE_RANDOM_BYTES
            ]
        )
        ephem_scalar = (
            mat.ephem_priv_scalar
            if mat.ephem_priv_scalar is not None
            else _derive_seeded_scalar(enc_seed)
        )
        ephem_priv_pem = scalar32_to_priv_pem(ephem_scalar)
    else:
        resolved_key = mat.k_img if mat.k_img is not None else os.urandom(AES_KEY_BYTES)
        resolved_nonce12 = (
            mat.nonce12 if mat.nonce12 is not None else os.urandom(NONCE_RANDOM_BYTES)
        )
        if mat.ephem_priv_scalar is not None:
            ephem_priv_pem = scalar32_to_priv_pem(mat.ephem_priv_scalar)
        else:
            ephem_priv_pem = _openssl(["ecparam", "-name", "prime256v1", "-genkey", "-noout"])

    if len(resolved_key) != AES_KEY_BYTES:
        _fail(f"content key must be {AES_KEY_BYTES} bytes, got {len(resolved_key)}")
    if len(resolved_nonce12) != NONCE_RANDOM_BYTES:
        _fail(f"nonce must be {NONCE_RANDOM_BYTES} bytes, got {len(resolved_nonce12)}")
    nonce_iv16 = resolved_nonce12 + NONCE_ZERO_COUNTER
    ephem_pubkey65 = priv_pem_to_pubkey65(ephem_priv_pem)
    return resolved_key, nonce_iv16, ephem_priv_pem, ephem_pubkey65


def pack_envelope(
    body_len: int,
    ephem_pubkey65: bytes,
    nonce_iv16: bytes,
    wrapped_key16: bytes,
    mac_key32: bytes,
) -> bytes:
    """Pack and HMAC-SHA256-authenticate a 148-byte ``R8EN`` encryption envelope."""
    flags = ENVELOPE_FLAG_ECIES_P256_AES128_CTR
    if body_len <= 0 or body_len > BODY_MAX:
        _fail(f"envelope body_len {body_len} out of range (1..{BODY_MAX})")
    validate_p256_pubkey(ephem_pubkey65)
    if len(nonce_iv16) != NONCE_IV_BYTES or nonce_iv16[NONCE_RANDOM_BYTES:] != NONCE_ZERO_COUNTER:
        _fail("nonce_iv must be 16 bytes ending with 4 zero counter bytes")
    if len(wrapped_key16) != WRAPPED_KEY_BYTES:
        _fail(f"wrapped key must be {WRAPPED_KEY_BYTES} bytes, got {len(wrapped_key16)}")
    if len(mac_key32) != MAC_KEY_BYTES:
        _fail(f"MAC key must be {MAC_KEY_BYTES} bytes, got {len(mac_key32)}")

    prefix = (
        struct.pack("<4I", ENVELOPE_MAGIC, ENVELOPE_VERSION, flags, body_len)
        + ephem_pubkey65
        + (b"\x00" * RESERVED_BYTES)
        + nonce_iv16
        + wrapped_key16
    )
    if len(prefix) != ENVELOPE_MAC_SPAN:
        _fail(f"internal layout error: envelope prefix {len(prefix)} != {ENVELOPE_MAC_SPAN}")
    mac_tag = hmac.new(mac_key32, prefix, hashlib.sha256).digest()
    envelope = prefix + mac_tag
    if len(envelope) != ENVELOPE_BYTES:
        _fail(f"internal layout error: envelope length {len(envelope)} != {ENVELOPE_BYTES}")
    return envelope


def parse_envelope(data: bytes) -> EnvelopeInfo:
    """Validate structural invariants of a 148-byte ``R8EN`` envelope and return its fields."""
    if len(data) != ENVELOPE_BYTES:
        _fail(f"R8EN envelope must be exactly {ENVELOPE_BYTES} bytes, got {len(data)}")
    magic, version, flags, body_len = struct.unpack("<4I", data[:ENVELOPE_HDR_BYTES])
    if magic != ENVELOPE_MAGIC:
        _fail(f"invalid envelope magic 0x{magic:08X} (expected 0x{ENVELOPE_MAGIC:08X})")
    if version != ENVELOPE_VERSION:
        _fail(f"unsupported envelope version {version} (expected {ENVELOPE_VERSION})")
    if (flags & ~ENVELOPE_FLAG_VALID_MASK) != 0 or (
        flags & ENVELOPE_FLAG_ECIES_P256_AES128_CTR
    ) == 0:
        _fail(f"invalid envelope flags 0x{flags:08X}")
    if body_len == 0 or body_len > BODY_MAX:
        _fail(f"envelope body_len {body_len} out of range (1..{BODY_MAX})")

    ephem_pubkey = data[ENVELOPE_PUBKEY_OFF:ENVELOPE_RESERVED_OFF]
    validate_p256_pubkey(ephem_pubkey)
    reserved = data[ENVELOPE_RESERVED_OFF:ENVELOPE_NONCE_OFF]
    if reserved != b"\x00" * RESERVED_BYTES:
        _fail(f"non-zero reserved bytes in envelope: {reserved.hex()}")
    nonce_iv = data[ENVELOPE_NONCE_OFF:ENVELOPE_WRAPPED_KEY_OFF]
    if nonce_iv[NONCE_RANDOM_BYTES:] != NONCE_ZERO_COUNTER:
        _fail("envelope nonce_iv initial 32-bit block counter must be zero")
    wrapped_key = data[ENVELOPE_WRAPPED_KEY_OFF:ENVELOPE_MAC_SPAN]
    mac_tag = data[ENVELOPE_MAC_SPAN:ENVELOPE_BYTES]
    return EnvelopeInfo(
        magic=magic,
        version=version,
        flags=flags,
        body_len=body_len,
        ephem_pubkey=ephem_pubkey,
        nonce_iv=nonce_iv,
        wrapped_key=wrapped_key,
        mac_tag=mac_tag,
    )


def encrypt_body(
    plaintext: bytes,
    device_pubkey65: bytes,
    *,
    enc_seed: bytes | None = None,
    material: EncryptionMaterial | None = None,
) -> tuple[bytes, bytes]:
    """Encrypt ``plaintext`` with AES-128-CTR and wrap ``K_img`` with ECIES-P256.

    Returns:
        ``(ciphertext, envelope_bytes)`` where ``len(ciphertext) == len(plaintext)``
        and ``len(envelope_bytes) == ENVELOPE_BYTES`` (148).
    """
    if len(plaintext) == 0 or len(plaintext) > BODY_MAX:
        _fail(f"body length {len(plaintext)} out of range (1..{BODY_MAX})")
    validate_p256_pubkey(device_pubkey65)

    resolved_key, nonce_iv16, ephem_priv_pem, ephem_pubkey65 = _resolve_ephemeral_inputs(
        enc_seed, material
    )
    shared_z = ecdh_p256(ephem_priv_pem, device_pubkey65)
    okm = hkdf_sha256(shared_z, info=HKDF_INFO, length=HKDF_OKM_BYTES)
    k_enc = okm[:AES_KEY_BYTES]
    k_mac = okm[AES_KEY_BYTES:]
    wrapped_key = aes128_ctr(k_enc, KEY_WRAP_ZERO_IV, resolved_key)
    envelope = pack_envelope(len(plaintext), ephem_pubkey65, nonce_iv16, wrapped_key, k_mac)
    ciphertext = aes128_ctr(resolved_key, nonce_iv16, plaintext)
    return ciphertext, envelope


def decrypt_body(
    ciphertext: bytes,
    envelope_bytes: bytes,
    device_priv_pem: Path | bytes,
) -> bytes:
    """Verify ``envelope_bytes`` HMAC-SHA256, unwrap ``K_img``, and decrypt ``ciphertext``."""
    env = parse_envelope(envelope_bytes)
    if len(ciphertext) != env.body_len:
        _fail(f"ciphertext length {len(ciphertext)} != envelope body_len {env.body_len}")

    priv_bytes = (
        device_priv_pem.read_bytes() if isinstance(device_priv_pem, Path) else device_priv_pem
    )
    shared_z = ecdh_p256(priv_bytes, env.ephem_pubkey)
    okm = hkdf_sha256(shared_z, info=HKDF_INFO, length=HKDF_OKM_BYTES)
    k_enc = okm[:AES_KEY_BYTES]
    k_mac = okm[AES_KEY_BYTES:]

    expected_mac = hmac.new(k_mac, envelope_bytes[:ENVELOPE_MAC_SPAN], hashlib.sha256).digest()
    if not hmac.compare_digest(expected_mac, env.mac_tag):
        _fail("envelope HMAC-SHA256 verification failed (wrong key or tampered envelope)")

    k_img = aes128_ctr(k_enc, KEY_WRAP_ZERO_IV, env.wrapped_key)
    return aes128_ctr(k_img, env.nonce_iv, ciphertext)


def _raw_sig_to_der(sig64: bytes) -> bytes:
    """Encode a 64-byte raw ``r || s`` ECDSA-P256 signature as ASN.1 DER."""
    if len(sig64) != ROT_SIG_BYTES:
        _fail(f"ECDSA-P256 signature must be {ROT_SIG_BYTES} bytes, got {len(sig64)}")
    r = int.from_bytes(sig64[:PRIVKEY_BYTES], "big")
    s = int.from_bytes(sig64[PRIVKEY_BYTES:], "big")
    if r <= 0 or r >= P256_ORDER or s <= 0 or s >= P256_ORDER:
        _fail("ECDSA-P256 signature components out of curve order range")

    def _enc_int(value: int) -> bytes:
        raw = value.to_bytes(PRIVKEY_BYTES, "big").lstrip(b"\x00") or b"\x00"
        if raw[0] & DER_HIGH_BIT:
            raw = b"\x00" + raw
        return bytes([DER_INTEGER_TAG, len(raw)]) + raw

    body = _enc_int(r) + _enc_int(s)
    return bytes([DER_SEQUENCE_TAG, len(body)]) + body


def parse_rot1_trailer(
    trailer: bytes,
    *,
    expected_body_len: int | None = None,
) -> dict[str, int | bytes]:
    """Validate structural fields of a 116-byte ``ROT1`` trailer."""
    if len(trailer) != ROT_TRAILER_BYTES:
        _fail(f"ROT1 trailer must be {ROT_TRAILER_BYTES} bytes, got {len(trailer)}")
    magic, version, img_version, body_len, sig_len = struct.unpack("<5I", trailer[:ROT_HDR_BYTES])
    if magic != ROT_MAGIC:
        _fail(f"invalid ROT1 trailer magic 0x{magic:08X} (expected 0x{ROT_MAGIC:08X})")
    if version != ROT_VERSION:
        _fail(f"unsupported ROT1 trailer version {version} (expected {ROT_VERSION})")
    if body_len == 0 or body_len > BODY_MAX:
        _fail(f"ROT1 body_len {body_len} out of range (1..{BODY_MAX})")
    if expected_body_len is not None and body_len != expected_body_len:
        _fail(f"ROT1 body_len {body_len} != expected {expected_body_len}")
    if sig_len != ROT_SIG_BYTES:
        _fail(f"ROT1 sig_len {sig_len} != {ROT_SIG_BYTES}")
    digest = trailer[ROT_HDR_BYTES : ROT_HDR_BYTES + ROT_DIGEST_BYTES]
    sig = trailer[ROT_HDR_BYTES + ROT_DIGEST_BYTES : ROT_TRAILER_BYTES]
    return {
        "magic": magic,
        "version": version,
        "img_version": img_version,
        "body_len": body_len,
        "sig_len": sig_len,
        "digest": digest,
        "sig": sig,
    }


def verify_rot1_trailer(
    plaintext_body: bytes,
    trailer: bytes,
    *,
    rot_pubkey_pem: Path | bytes | None = None,
) -> dict[str, int | bytes]:
    """Verify ``ROT1`` digest and optional ECDSA-P256 signature over ``plaintext_body``."""
    info = parse_rot1_trailer(trailer, expected_body_len=len(plaintext_body))
    computed_digest = hashlib.sha256(plaintext_body).digest()
    stored_digest = info["digest"]
    if not isinstance(stored_digest, bytes) or not hmac.compare_digest(
        computed_digest, stored_digest
    ):
        _fail("ROT1 SHA-256 digest mismatch over plaintext body")

    if rot_pubkey_pem is not None:
        pub_bytes = (
            rot_pubkey_pem.read_bytes() if isinstance(rot_pubkey_pem, Path) else rot_pubkey_pem
        )
        img_version = info["img_version"]
        sig_bytes = info["sig"]
        if not isinstance(img_version, int) or not isinstance(sig_bytes, bytes):
            _fail("internal ROT1 parser type error")
        signed_material = struct.pack("<I", img_version) + computed_digest
        der_sig = _raw_sig_to_der(sig_bytes)
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            pub_path = root / "rot_pub.pem"
            msg_path = root / "msg.bin"
            sig_path = root / "sig.der"
            pub_path.write_bytes(pub_bytes)
            msg_path.write_bytes(signed_material)
            sig_path.write_bytes(der_sig)
            _openssl(
                [
                    "dgst",
                    "-sha256",
                    "-verify",
                    str(pub_path),
                    "-signature",
                    str(sig_path),
                    str(msg_path),
                ]
            )
    return info


def encrypt_signed_image(
    signed_plaintext: bytes,
    device_pubkey65: bytes,
    *,
    enc_seed: bytes | None = None,
    trailer_size: int = ROT_TRAILER_BYTES,
) -> bytes:
    """Encrypt a plaintext-signed ``[body][ROT1]`` image into ``[ciphertext][R8EN][ROT1]``.

    The ``ROT1`` trailer is preserved verbatim after the ``R8EN`` envelope so its
    digest and ECDSA-P256 signature continue to authenticate the plaintext body.
    """
    if trailer_size != ROT_TRAILER_BYTES:
        _fail(f"unsupported ROT1 trailer size {trailer_size} (expected {ROT_TRAILER_BYTES})")
    if len(signed_plaintext) <= trailer_size:
        _fail(f"signed image length {len(signed_plaintext)} <= trailer size {trailer_size}")
    body_len = len(signed_plaintext) - trailer_size
    plaintext_body = signed_plaintext[:body_len]
    rot1_trailer = signed_plaintext[body_len:]
    verify_rot1_trailer(plaintext_body, rot1_trailer)
    ciphertext, envelope = encrypt_body(plaintext_body, device_pubkey65, enc_seed=enc_seed)
    return ciphertext + envelope + rot1_trailer


def decrypt_signed_image(
    encrypted_image: bytes,
    device_priv_pem: Path | bytes,
    *,
    rot_pubkey_pem: Path | bytes | None = None,
    trailer_size: int = ROT_TRAILER_BYTES,
) -> tuple[bytes, bytes]:
    """Decrypt ``[ciphertext][R8EN][ROT1]`` and verify ``ROT1`` over recovered plaintext.

    Returns:
        ``(plaintext_body, rot1_trailer)``.
    """
    if trailer_size != ROT_TRAILER_BYTES:
        _fail(f"unsupported ROT1 trailer size {trailer_size} (expected {ROT_TRAILER_BYTES})")
    overhead = ENVELOPE_BYTES + trailer_size
    if len(encrypted_image) <= overhead:
        _fail(f"encrypted signed image length {len(encrypted_image)} <= overhead {overhead}")
    body_len = len(encrypted_image) - overhead
    ciphertext = encrypted_image[:body_len]
    envelope = encrypted_image[body_len : body_len + ENVELOPE_BYTES]
    rot1_trailer = encrypted_image[body_len + ENVELOPE_BYTES :]
    parse_rot1_trailer(rot1_trailer, expected_body_len=body_len)
    plaintext_body = decrypt_body(ciphertext, envelope, device_priv_pem)
    verify_rot1_trailer(plaintext_body, rot1_trailer, rot_pubkey_pem=rot_pubkey_pem)
    return plaintext_body, rot1_trailer


def cmd_encrypt(args: argparse.Namespace) -> int:
    """Encrypt an unsigned body or a ``rot_sign.py``-signed image."""
    in_path = Path(args.input_path)
    if not in_path.is_file():
        _fail(f"input image not found: {in_path}")
    raw = in_path.read_bytes()
    pubkey65 = load_device_pubkey(Path(args.pubkey))
    seed = parse_seed_hex(args.enc_seed) if args.enc_seed else None
    if args.signed:
        out_bytes = encrypt_signed_image(raw, pubkey65, enc_seed=seed)
        body_len = len(raw) - ROT_TRAILER_BYTES
        kind = "signed+encrypted"
    else:
        ciphertext, envelope = encrypt_body(raw, pubkey65, enc_seed=seed)
        out_bytes = ciphertext + envelope
        body_len = len(raw)
        kind = "encrypted"
    _write_output_atomic(Path(args.out), out_bytes, secret=False)
    sys.stdout.write(
        f"dfu_image_encrypt: {kind} {body_len} body bytes -> {args.out} ({len(out_bytes)} bytes)\n"
    )
    return 0


def cmd_decrypt(args: argparse.Namespace) -> int:
    """Decrypt an encrypted image and verify envelope HMAC (and ``ROT1`` if ``--signed``)."""
    in_path = Path(args.input_path)
    if not in_path.is_file():
        _fail(f"encrypted input image not found: {in_path}")
    raw = in_path.read_bytes()
    priv_path = Path(args.priv_pem)
    if not priv_path.is_file():
        _fail(f"device private key PEM not found: {priv_path}")
    rot_pub: Path | None = None
    if args.rot_pubkey_pem:
        rot_pub = Path(args.rot_pubkey_pem)
        if not rot_pub.is_file():
            _fail(f"RoT public key PEM not found: {rot_pub}")
    if args.signed:
        plaintext, trailer = decrypt_signed_image(raw, priv_path, rot_pubkey_pem=rot_pub)
        out_bytes = plaintext + trailer
    else:
        if len(raw) <= ENVELOPE_BYTES:
            _fail(f"encrypted image length {len(raw)} <= envelope {ENVELOPE_BYTES}")
        body_len = len(raw) - ENVELOPE_BYTES
        out_bytes = decrypt_body(raw[:body_len], raw[body_len:], priv_path)
    _write_output_atomic(Path(args.out), out_bytes, secret=True)
    sys.stdout.write(f"dfu_image_encrypt: decrypted -> {args.out} ({len(out_bytes)} bytes)\n")
    return 0


def _require(cond: bool, what: str) -> None:
    """Fail closed during selftest when ``cond`` does not hold."""
    if not cond:
        _fail(f"selftest FAILED: {what}")


def cmd_selftest(_args: argparse.Namespace) -> int:
    """Run an isolated end-to-end ECIES-P256 + AES-128-CTR round-trip self-test."""
    priv_pem = _openssl(["ecparam", "-name", "prime256v1", "-genkey", "-noout"])
    pubkey65 = priv_pem_to_pubkey65(priv_pem)
    plaintext = bytes((i * 13 + 7) & 0xFF for i in range(SELFTEST_BODY_BYTES))
    ciphertext, envelope = encrypt_body(plaintext, pubkey65)
    _require(len(ciphertext) == len(plaintext), "ciphertext length")
    _require(ciphertext != plaintext, "ciphertext differs from plaintext")
    _require(len(envelope) == ENVELOPE_BYTES, "envelope length")
    recovered = decrypt_body(ciphertext, envelope, priv_pem)
    _require(recovered == plaintext, "plaintext round-trip recovery")

    # Adversarial check: tampered MAC tag and wrong private key must fail closed.
    bad_env = bytearray(envelope)
    bad_env[-1] ^= 0x01
    try:
        decrypt_body(ciphertext, bytes(bad_env), priv_pem)
    except SystemExit as exc:
        _require(exc.code not in (0, None), "tampered MAC exit code")
    else:
        _fail("selftest FAILED: tampered envelope MAC was accepted")

    wrong_priv = _openssl(["ecparam", "-name", "prime256v1", "-genkey", "-noout"])
    try:
        decrypt_body(ciphertext, envelope, wrong_priv)
    except SystemExit as exc:
        _require(exc.code not in (0, None), "wrong key exit code")
    else:
        _fail("selftest FAILED: wrong device private key was accepted")

    sys.stdout.write("dfu_image_encrypt.py selftest: PASS\n")
    return 0


def _build_parser() -> argparse.ArgumentParser:
    """Build the CLI argument parser."""
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = parser.add_subparsers(dest="cmd", required=True)

    enc = sub.add_parser("encrypt", help="encrypt an image body or signed [body][ROT1] image")
    enc.add_argument("--in", dest="input_path", required=True, help="input plaintext image path")
    enc.add_argument("--out", required=True, help="output encrypted image path")
    enc.add_argument(
        "--pubkey",
        required=True,
        help="device P-256 public key (PEM, 65-byte 0x04||X||Y, or 64-byte X||Y)",
    )
    enc.add_argument(
        "--signed",
        action="store_true",
        help="input is [body][ROT1]; keep plaintext-signed ROT1 trailer after R8EN envelope",
    )
    enc.add_argument(
        "--enc-seed",
        default="",
        help="optional hex seed (>= 16 bytes) for deterministic testing (default: OS CSPRNG)",
    )
    enc.set_defaults(func=cmd_encrypt)

    dec = sub.add_parser("decrypt", help="decrypt an encrypted image for verification")
    dec.add_argument("--in", dest="input_path", required=True, help="input encrypted image path")
    dec.add_argument("--out", required=True, help="output decrypted image path")
    dec.add_argument("--priv-pem", required=True, help="device P-256 private key PEM")
    dec.add_argument(
        "--signed",
        action="store_true",
        help="input is [ciphertext][R8EN][ROT1]; verify ROT1 over recovered plaintext",
    )
    dec.add_argument(
        "--rot-pubkey-pem",
        default="",
        help="optional RoT public key PEM to verify the ROT1 ECDSA-P256 signature",
    )
    dec.set_defaults(func=cmd_decrypt)

    st = sub.add_parser("selftest", help="run ECIES-P256 + AES-128-CTR round-trip self-test")
    st.set_defaults(func=cmd_selftest)
    return parser


def main(argv: list[str] | None = None) -> int:
    """Parse CLI arguments and dispatch to the selected subcommand."""
    args = _build_parser().parse_args(argv)
    return int(args.func(args))


if __name__ == "__main__":
    sys.exit(main())
