#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Unit and round-trip tests for DFU / Secure-Boot image encryption tooling."""

from __future__ import annotations

import hashlib
import importlib.util
import io
import shutil
import stat
import struct
import subprocess
import sys
import tempfile
import unittest
import zlib
from collections.abc import Callable
from contextlib import redirect_stdout
from pathlib import Path
from types import ModuleType

sys.path.insert(0, str(Path(__file__).resolve().parent))
import dfu_enc_key_provision as prov
import dfu_image_encrypt as enc
import rot_sign

SECRETS_DIR = Path(__file__).resolve().parent
REPO_ROOT = SECRETS_DIR.parents[1]
STAGE_SLOT_SCRIPT = (
    REPO_ROOT
    / "examples"
    / "ek_ra8d2"
    / "hw_validated"
    / "hil"
    / "dfu_bootloader"
    / "scripts"
    / "stage_slot_image.py"
)
SIGN_AND_MERGE_SCRIPT = (
    REPO_ROOT
    / "examples"
    / "ek_ra8d2"
    / "hw_pending"
    / "secure_boot_ns_hil"
    / "scripts"
    / "sign_and_merge.py"
)
ROT_SIGN_SCRIPT = SECRETS_DIR / "rot_sign.py"

# Deterministic golden interop vector shared with the C/Zig bootloader tests.
# Uses the same synthetic device scalar d_dev as test_dfu_enc_key_provision.py.
GOLDEN_DEVICE_SCALAR_HEX = "3b1142557a8901ce44229910abcdef01123456789abcdef0fedcba9876543210"
GOLDEN_DEVICE_PUBKEY_HEX = (
    "04b7296ad526c6b562b52d18430f3933bc7670958e34746decfcb223593f60aa"
    "136210bfbe6acf2de95fccb212a6c7b21c4a907214b8bae640ada13c57eda7108c"
)
GOLDEN_EPHEM_SCALAR_HEX = "c9afa9d845ba75166b5c215767b1d6934e50c3db36e89b127b8a622b120f6721"
GOLDEN_EPHEM_PUBKEY_HEX = (
    "0460fed4ba255a9d31c961eb74c6356d68c049b8923b61fa6ce669622e60f29f"
    "b67903fe1008b8bc99a41ae9e95628bc64f2f1b20c2d7e9f5177a3c294d4462299"
)
GOLDEN_SHARED_Z_HEX = "3c9dc8ac863f54a9d2bdd3caef588ee9b485f22d9e59ebf95b6e7b40ba4e2e7b"
GOLDEN_K_ENC_HEX = "16bf772ce4647324d1c2aed3ba91c5be"
GOLDEN_K_MAC_HEX = "50a26ef2a2a0ca6e7cdcf6396cbc3a66464aa67f04c483793794479999295fab"
GOLDEN_K_IMG_HEX = "00112233445566778899aabbccddeeff"
GOLDEN_NONCE12_HEX = "a0a1a2a3a4a5a6a7a8a9aaab"
GOLDEN_NONCE_IV_HEX = "a0a1a2a3a4a5a6a7a8a9aaab00000000"
GOLDEN_WRAPPED_KEY_HEX = "a6208134896b18293178fe3b635df400"
GOLDEN_MAC_TAG_HEX = "6705d12405b31a7c8d5d3f7d9dc96189c189e93b0cf43f13e0d34fe637dbfef8"
GOLDEN_ENVELOPE_HEX = (
    "4e453852010000000100000040000000"
    "0460fed4ba255a9d31c961eb74c6356d68c049b8923b61fa6ce669622e60f29f"
    "b67903fe1008b8bc99a41ae9e95628bc64f2f1b20c2d7e9f5177a3c294d4462299"
    "000000"
    "a0a1a2a3a4a5a6a7a8a9aaab00000000"
    "a6208134896b18293178fe3b635df400"
    "6705d12405b31a7c8d5d3f7d9dc96189c189e93b0cf43f13e0d34fe637dbfef8"
)
GOLDEN_PLAINTEXT_HEX = (
    "05101b26313c47525d68737e89949faab5c0cbd6e1ecf7020d18232e39444f5a"
    "65707b86919ca7b2bdc8d3dee9f4ff0a15202b36414c57626d78838e99a4afba"
)
GOLDEN_CIPHERTEXT_HEX = (
    "9df8ea74231a7f6e3c3a6258a0012502f7ce43571593a842eb71789501689724"
    "667cfe711ef37062b6a41bc17e97c9b4c41361c74fb80453325ea7b13718b234"
)

TEST_SEED_A = "00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff"
TEST_SEED_B = "ffeeddccbbaa99887766554433221100ffeeddccbbaa99887766554433221100"
TEST_IMG_VERSION = 9
TEST_SLOT_SEQ = 5
TEST_NS_BODY_LEN = 256
IHEX_REC_DATA = 0x00
IHEX_REC_EOF = 0x01
IHEX_REC_ELA = 0x04
EXEC_MODE = 0o755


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


def _load_script_module(name: str, path: Path) -> ModuleType:
    existing = sys.modules.get(name)
    if existing is not None:
        return existing
    spec = importlib.util.spec_from_file_location(name, path)
    if spec is None or spec.loader is None:
        msg = f"unable to load script module {path}"
        raise AssertionError(msg)
    mod = importlib.util.module_from_spec(spec)
    sys.modules[name] = mod
    spec.loader.exec_module(mod)
    return mod


def _parse_ihex(hex_text: str) -> dict[int, int]:
    """Parse Intel HEX records into an ``{absolute_addr: byte_val}`` map."""
    mem: dict[int, int] = {}
    upper = 0
    for raw_line in hex_text.splitlines():
        line = raw_line.strip()
        if not line:
            continue
        _expect(line.startswith(":"), f"malformed ihex line: {line}")
        rec = bytes.fromhex(line[1:])
        _expect_eq(sum(rec) & 0xFF, 0)
        count = rec[0]
        addr = (rec[1] << 8) | rec[2]
        rtype = rec[3]
        payload = rec[4 : 4 + count]
        if rtype == IHEX_REC_ELA:
            upper = ((payload[0] << 8) | payload[1]) << 16
        elif rtype == IHEX_REC_DATA:
            for idx, b in enumerate(payload):
                mem[upper + addr + idx] = b
        elif rtype == IHEX_REC_EOF:
            break
    return mem


def _read_span(mem: dict[int, int], base: int, length: int) -> bytes:
    return bytes(mem[base + i] for i in range(length))


def _provision_device_keys(root: Path, prefix: str = "dev") -> tuple[Path, Path, Path, Path]:
    """Provision a device P-256 keypair and emit PEM, 65B, and 64B pubkey files."""
    priv_pem = root / f"{prefix}_priv.pem"
    pub_pem = root / f"{prefix}_pub.pem"
    pub_bin = root / f"{prefix}_pub.bin"
    pub_xy = root / f"{prefix}_pub_xy.bin"
    rc = prov.main(
        [
            "provision",
            "--priv-pem",
            str(priv_pem),
            "--pubkey-pem",
            str(pub_pem),
            "--pubkey-bin",
            str(pub_bin),
        ]
    )
    _expect_eq(rc, 0)
    pub_xy.write_bytes(pub_bin.read_bytes()[1:])
    return priv_pem, pub_pem, pub_bin, pub_xy


def _make_rot_keypair(root: Path) -> tuple[Path, Path]:
    """Generate a throwaway RoT ECDSA-P256 signing keypair (priv PEM, pub PEM)."""
    rot_priv = root / "rot_priv.pem"
    rot_pub = root / "rot_pub.pem"
    rot_sign.keygen(rot_priv)
    pub_pem = enc.pubkey65_to_spki_pem(rot_sign.public_key(rot_priv))
    rot_pub.write_bytes(pub_pem)
    return rot_priv, rot_pub


def _write_executable(path: Path, body: str) -> None:
    path.write_text(body, encoding="ascii")
    path.chmod(EXEC_MODE)


def _make_mock_objcopy_and_merge(root: Path) -> tuple[Path, Path]:
    """Create tiny stdlib-only mock objcopy and merge_ihex scripts for host testing."""
    mock_objcopy = root / "mock_objcopy.py"
    _write_executable(
        mock_objcopy,
        "#!/usr/bin/env python3\n"
        "import sys\n"
        "from pathlib import Path\n"
        "args = sys.argv[1:]\n"
        "if args[:2] == ['-O', 'binary']:\n"
        "    Path(args[3]).write_bytes(Path(args[2]).read_bytes())\n"
        "    sys.exit(0)\n"
        "load_addr = 0\n"
        "for a in args:\n"
        "    if a.startswith('--change-addresses='):\n"
        "        load_addr = int(a.split('=', 1)[1], 0)\n"
        "data = Path(args[-2]).read_bytes()\n"
        "out = []\n"
        "hi = (load_addr >> 16) & 0xFFFF\n"
        "ela = bytes([2, 0, 0, 4, (hi >> 8) & 0xFF, hi & 0xFF])\n"
        "out.append(':' + ela.hex().upper() + f'{((-sum(ela)) & 0xFF):02X}')\n"
        "lo = load_addr & 0xFFFF\n"
        "for i in range(0, len(data), 16):\n"
        "    ch = data[i:i+16]\n"
        "    ad = lo + i\n"
        "    r = bytes([len(ch), (ad >> 8) & 0xFF, ad & 0xFF, 0]) + ch\n"
        "    out.append(':' + r.hex().upper() + f'{((-sum(r)) & 0xFF):02X}')\n"
        "out.append(':00000001FF')\n"
        "Path(args[-1]).write_text('\\n'.join(out) + '\\n', encoding='ascii')\n",
    )

    mock_merge = root / "mock_merge.py"
    _write_executable(
        mock_merge,
        "#!/usr/bin/env python3\n"
        "import sys\n"
        "from pathlib import Path\n"
        "sec = [l for l in Path(sys.argv[1]).read_text('ascii').splitlines()"
        " if l.strip() != ':00000001FF']\n"
        "ns = Path(sys.argv[2]).read_text('ascii').splitlines()\n"
        "Path(sys.argv[3]).write_text('\\n'.join(sec + ns) + '\\n', encoding='ascii')\n",
    )
    return mock_objcopy, mock_merge


class TestDfuImageEncrypt(unittest.TestCase):
    """Exercise ECIES-P256 + AES-128-CTR encryption, negative cases, and tooling integration."""

    def test_selftest_roundtrip(self) -> None:
        """Standalone module selftest passes cleanly."""
        with redirect_stdout(io.StringIO()):
            _expect_eq(enc.main(["selftest"]), 0)

    def test_golden_interop_vector(self) -> None:
        """Deterministic ECIES-P256 + AES-128-CTR bytes match the pinned bootloader vector."""
        d_dev = bytes.fromhex(GOLDEN_DEVICE_SCALAR_HEX)
        d_e = bytes.fromhex(GOLDEN_EPHEM_SCALAR_HEX)
        k_img = bytes.fromhex(GOLDEN_K_IMG_HEX)
        nonce12 = bytes.fromhex(GOLDEN_NONCE12_HEX)
        plaintext = bytes.fromhex(GOLDEN_PLAINTEXT_HEX)

        dev_priv_pem = enc.scalar32_to_priv_pem(d_dev)
        q_dev = enc.priv_pem_to_pubkey65(dev_priv_pem)
        _expect_eq(q_dev.hex(), GOLDEN_DEVICE_PUBKEY_HEX)

        ephem_priv_pem = enc.scalar32_to_priv_pem(d_e)
        q_e = enc.priv_pem_to_pubkey65(ephem_priv_pem)
        _expect_eq(q_e.hex(), GOLDEN_EPHEM_PUBKEY_HEX)

        shared_z = enc.ecdh_p256(ephem_priv_pem, q_dev)
        _expect_eq(shared_z.hex(), GOLDEN_SHARED_Z_HEX)
        _expect_eq(enc.ecdh_p256(dev_priv_pem, q_e), shared_z)

        okm = enc.hkdf_sha256(shared_z)
        _expect_eq(okm[: enc.AES_KEY_BYTES].hex(), GOLDEN_K_ENC_HEX)
        _expect_eq(okm[enc.AES_KEY_BYTES :].hex(), GOLDEN_K_MAC_HEX)

        ciphertext, envelope = enc.encrypt_body(
            plaintext,
            q_dev,
            material=enc.EncryptionMaterial(
                k_img=k_img,
                nonce12=nonce12,
                ephem_priv_scalar=d_e,
            ),
        )
        _expect_eq(envelope.hex(), GOLDEN_ENVELOPE_HEX)
        _expect_eq(ciphertext.hex(), GOLDEN_CIPHERTEXT_HEX)

        parsed = enc.parse_envelope(envelope)
        _expect_eq(parsed.nonce_iv.hex(), GOLDEN_NONCE_IV_HEX)
        _expect_eq(parsed.wrapped_key.hex(), GOLDEN_WRAPPED_KEY_HEX)
        _expect_eq(parsed.mac_tag.hex(), GOLDEN_MAC_TAG_HEX)

        recovered = enc.decrypt_body(ciphertext, envelope, dev_priv_pem)
        _expect_eq(recovered, plaintext)

    def test_signed_roundtrip_all_pubkey_formats_and_plaintext_signature(self) -> None:
        """PEM, 65B, and 64B device pubkeys round-trip while ROT1 stays over plaintext."""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            dev_priv, pub_pem, pub_bin, pub_xy = _provision_device_keys(root)
            rot_priv, rot_pub = _make_rot_keypair(root)

            plaintext = bytes((i * 29 + 13) & 0xFF for i in range(256))
            signed_plain = rot_sign.sign_body(rot_priv, plaintext, img_version=TEST_IMG_VERSION)
            orig_trailer = signed_plain[len(plaintext) :]

            for pub_path in (pub_pem, pub_bin, pub_xy):
                pubkey65 = enc.load_device_pubkey(pub_path)
                encrypted = enc.encrypt_signed_image(signed_plain, pubkey65)
                _expect_eq(
                    len(encrypted),
                    len(plaintext) + enc.ENVELOPE_BYTES + enc.ROT_TRAILER_BYTES,
                )
                ct = encrypted[: len(plaintext)]
                env = encrypted[len(plaintext) : len(plaintext) + enc.ENVELOPE_BYTES]
                trailer = encrypted[len(plaintext) + enc.ENVELOPE_BYTES :]
                _expect(ct != plaintext, "ciphertext must differ from plaintext")
                _expect_eq(struct.unpack("<I", env[:4])[0], enc.ENVELOPE_MAGIC)
                _expect_eq(trailer, orig_trailer)

                recovered, out_trailer = enc.decrypt_signed_image(
                    encrypted, dev_priv, rot_pubkey_pem=rot_pub
                )
                _expect_eq(recovered, plaintext)
                _expect_eq(out_trailer, orig_trailer)

    def test_random_and_deterministic_seed_behaviour(self) -> None:
        """Default encryption uses fresh randomness; --enc-seed is deterministic."""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            dev_priv, pub_pem, _, _ = _provision_device_keys(root)
            pubkey65 = enc.load_device_pubkey(pub_pem)
            plaintext = bytes(range(128))

            ct1, env1 = enc.encrypt_body(plaintext, pubkey65)
            ct2, env2 = enc.encrypt_body(plaintext, pubkey65)
            _expect(ct1 != ct2, "default encryption must produce distinct ciphertexts")
            _expect(env1 != env2, "default encryption must produce distinct envelopes")
            _expect_eq(enc.decrypt_body(ct1, env1, dev_priv), plaintext)
            _expect_eq(enc.decrypt_body(ct2, env2, dev_priv), plaintext)

            seed_a = enc.parse_seed_hex(TEST_SEED_A)
            seed_b = enc.parse_seed_hex(TEST_SEED_B)
            s_ct1, s_env1 = enc.encrypt_body(plaintext, pubkey65, enc_seed=seed_a)
            s_ct2, s_env2 = enc.encrypt_body(plaintext, pubkey65, enc_seed=seed_a)
            s_ct3, s_env3 = enc.encrypt_body(plaintext, pubkey65, enc_seed=seed_b)
            _expect_eq(s_ct1, s_ct2)
            _expect_eq(s_env1, s_env2)
            _expect(s_ct1 != s_ct3, "distinct seeds must produce distinct ciphertexts")
            _expect(s_env1 != s_env3, "distinct seeds must produce distinct envelopes")

    def test_negative_wrong_key_and_tampering(self) -> None:
        """Wrong device key, tampered ciphertext, tampered envelope, and tampered ROT1 fail."""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            dev_priv, pub_pem, _, _ = _provision_device_keys(root, "dev_a")
            wrong_priv, other_pub_pem, _, _ = _provision_device_keys(root, "dev_b")
            rot_priv, rot_pub = _make_rot_keypair(root)

            plaintext = bytes((i * 17 + 3) & 0xFF for i in range(160))
            signed_plain = rot_sign.sign_body(rot_priv, plaintext, img_version=TEST_IMG_VERSION)
            encrypted = enc.encrypt_signed_image(signed_plain, enc.load_device_pubkey(pub_pem))

            # 1. Wrong device private key fails cleanly at HMAC check.
            _expect_nonzero_exit(
                lambda: enc.decrypt_signed_image(encrypted, wrong_priv, rot_pubkey_pem=rot_pub)
            )

            # 2. Tampered ciphertext fails ROT1 digest + signature after decrypt.
            bad_ct = bytearray(encrypted)
            bad_ct[17] ^= 0x01
            _expect_nonzero_exit(
                lambda: enc.decrypt_signed_image(bytes(bad_ct), dev_priv, rot_pubkey_pem=rot_pub)
            )

            # 3. Tampered envelope metadata, nonce, wrapped key, MAC tag, and ephem pubkey.
            env_base = len(plaintext)
            tamper_offsets = (
                env_base + 0,  # magic
                env_base + 4,  # version
                env_base + 8,  # flags
                env_base + 12,  # body_len
                env_base + enc.ENVELOPE_PUBKEY_OFF + 10,  # ephem_pubkey off-curve
                env_base + enc.ENVELOPE_RESERVED_OFF,  # reserved non-zero
                env_base + enc.ENVELOPE_NONCE_OFF,  # nonce random byte
                env_base + enc.ENVELOPE_NONCE_OFF + 15,  # nonce counter non-zero
                env_base + enc.ENVELOPE_WRAPPED_KEY_OFF,  # wrapped_key
                env_base + enc.ENVELOPE_MAC_SPAN,  # mac_tag
            )
            for off in tamper_offsets:
                mut = bytearray(encrypted)
                mut[off] ^= 0x01
                _expect_nonzero_exit(
                    lambda b=bytes(mut): enc.decrypt_signed_image(
                        b, dev_priv, rot_pubkey_pem=rot_pub
                    )
                )

            # 4. Swapping ephem_pubkey to a different valid on-curve P-256 point fails HMAC.
            other_q = enc.load_device_pubkey(other_pub_pem)
            swapped_q = bytearray(encrypted)
            swapped_q[env_base + enc.ENVELOPE_PUBKEY_OFF : env_base + enc.ENVELOPE_RESERVED_OFF] = (
                other_q
            )
            _expect_nonzero_exit(
                lambda: enc.decrypt_signed_image(bytes(swapped_q), dev_priv, rot_pubkey_pem=rot_pub)
            )

            # 5. Tampered ROT1 img_version fails ECDSA verification.
            bad_ver = bytearray(encrypted)
            bad_ver[env_base + enc.ENVELOPE_BYTES + 8] ^= 0x01
            _expect_nonzero_exit(
                lambda: enc.decrypt_signed_image(bytes(bad_ver), dev_priv, rot_pubkey_pem=rot_pub)
            )

    def test_invalid_pubkey_inputs_rejected(self) -> None:
        """Private keys, off-curve points, bad lengths, and non-P256 PEMs are rejected."""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            dev_priv, _, pub_bin, _ = _provision_device_keys(root)
            good65 = pub_bin.read_bytes()

            # Private key passed as --encrypt-pubkey must fail closed.
            _expect_nonzero_exit(lambda: enc.load_device_pubkey(dev_priv))

            # Missing and empty files.
            _expect_nonzero_exit(lambda: enc.load_device_pubkey(root / "missing.pub"))
            empty = root / "empty.bin"
            empty.write_bytes(b"")
            _expect_nonzero_exit(lambda: enc.load_device_pubkey(empty))

            # Off-curve 65-byte point, wrong prefix, wrong byte lengths.
            off_curve = bytearray(good65)
            off_curve[-1] ^= 0x01
            bad_prefix = bytearray(good65)
            bad_prefix[0] = 0x02
            for idx, payload in enumerate(
                (bytes(off_curve), bytes(bad_prefix), b"\x04" * 32, b"\x04" * 63, b"\x04" * 66)
            ):
                p = root / f"bad_{idx}.bin"
                p.write_bytes(payload)
                _expect_nonzero_exit(lambda path=p: enc.load_device_pubkey(path))

            # Non-P256 curve PEM (secp384r1) rejected.
            openssl_bin = shutil.which("openssl")
            _expect(openssl_bin is not None, "openssl binary must be available on PATH")
            p384_priv = subprocess.run(  # noqa: S603 -- resolved OpenSSL binary, fixed curve fixture
                [str(openssl_bin), "ecparam", "-name", "secp384r1", "-genkey", "-noout"],
                capture_output=True,
                check=True,
            ).stdout
            p384_pub = subprocess.run(  # noqa: S603 -- resolved OpenSSL binary, fixed curve fixture
                [str(openssl_bin), "ec", "-pubout"],
                input=p384_priv,
                capture_output=True,
                check=True,
            ).stdout
            p384_path = root / "p384.pub.pem"
            p384_path.write_bytes(p384_pub)
            _expect_nonzero_exit(lambda: enc.load_device_pubkey(p384_path))

    def test_cli_encrypt_decrypt_roundtrip(self) -> None:
        """CLI encrypt and decrypt subcommands round-trip both signed and unsigned images."""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            dev_priv, pub_pem, _, _ = _provision_device_keys(root)
            rot_priv, rot_pub = _make_rot_keypair(root)

            plaintext = bytes((i * 7 + 1) & 0xFF for i in range(192))
            signed_in = root / "signed.bin"
            enc_out = root / "enc.bin"
            dec_out = root / "dec.bin"
            signed_bytes = rot_sign.sign_body(rot_priv, plaintext, img_version=TEST_IMG_VERSION)
            signed_in.write_bytes(signed_bytes)

            with redirect_stdout(io.StringIO()):
                _expect_eq(
                    enc.main(
                        [
                            "encrypt",
                            "--in",
                            str(signed_in),
                            "--out",
                            str(enc_out),
                            "--pubkey",
                            str(pub_pem),
                            "--signed",
                            "--enc-seed",
                            TEST_SEED_A,
                        ]
                    ),
                    0,
                )
                _expect_eq(
                    enc.main(
                        [
                            "decrypt",
                            "--in",
                            str(enc_out),
                            "--out",
                            str(dec_out),
                            "--priv-pem",
                            str(dev_priv),
                            "--signed",
                            "--rot-pubkey-pem",
                            str(rot_pub),
                        ]
                    ),
                    0,
                )
            _expect_eq(dec_out.read_bytes(), signed_bytes)

    def test_stage_slot_image_signed_encrypted_and_backward_compat(self) -> None:
        """stage_slot_image.py preserves plain/signed modes and round-trips encrypted slots."""
        stager = _load_script_module("stage_slot_image", STAGE_SLOT_SCRIPT)
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            dev_priv, pub_pem, pub_bin, _ = _provision_device_keys(root)
            rot_priv, rot_pub = _make_rot_keypair(root)

            plaintext = bytes((i * 31 + 19) & 0xFF for i in range(256))
            signed_bytes = rot_sign.sign_body(rot_priv, plaintext, img_version=TEST_IMG_VERSION)
            plain_in = root / "app.bin"
            signed_in = root / "app_signed.bin"
            plain_in.write_bytes(plaintext)
            signed_in.write_bytes(signed_bytes)

            # 1. Backward compatibility: signed plaintext mode unchanged.
            hex_signed = root / "slotA_signed.hex"
            with redirect_stdout(io.StringIO()):
                _expect_eq(
                    stager.main(
                        [
                            "--payload",
                            str(signed_in),
                            "--slot",
                            "a",
                            "--seq",
                            str(TEST_SLOT_SEQ),
                            "--signed",
                            "--out",
                            str(hex_signed),
                        ]
                    ),
                    0,
                )
            mem_plain = _parse_ihex(hex_signed.read_text("ascii"))
            slot_a = stager.SLOT_BASE["a"]
            _expect_eq(_read_span(mem_plain, slot_a, len(signed_bytes)), signed_bytes)

            # 2. Signed + encrypted mode (testing both PEM and raw 65B pubkey).
            for idx, pk in enumerate((pub_pem, pub_bin)):
                hex_enc = root / f"slotB_enc_{idx}.hex"
                with redirect_stdout(io.StringIO()):
                    _expect_eq(
                        stager.main(
                            [
                                "--payload",
                                str(signed_in),
                                "--slot",
                                "b",
                                "--seq",
                                str(TEST_SLOT_SEQ),
                                "--signed",
                                "--encrypt-pubkey",
                                str(pk),
                                "--enc-seed",
                                TEST_SEED_A,
                                "--out",
                                str(hex_enc),
                            ]
                        ),
                        0,
                    )
                mem = _parse_ihex(hex_enc.read_text("ascii"))
                slot_b = stager.SLOT_BASE["b"]
                hdr_bytes = _read_span(mem, slot_b + stager.HDR_OFFSET, 32)
                magic, seq, img_len, img_crc, entry = struct.unpack("<5I", hdr_bytes[:20])
                _expect_eq(magic, stager.HDR_MAGIC)
                _expect_eq(seq, TEST_SLOT_SEQ)
                _expect_eq(img_len, len(plaintext))
                _expect_eq(entry, stager.RUN_BASE)

                total_len = img_len + enc.ENVELOPE_BYTES + enc.ROT_TRAILER_BYTES
                staged_blob = _read_span(mem, slot_b, total_len)
                ct_body = staged_blob[:img_len]
                _expect(ct_body != plaintext, "slot body at rest must be ciphertext")
                _expect_eq(img_crc, zlib.crc32(ct_body) & 0xFFFFFFFF)

                recovered, trailer = enc.decrypt_signed_image(
                    staged_blob, dev_priv, rot_pubkey_pem=rot_pub
                )
                _expect_eq(recovered, plaintext)
                _expect_eq(trailer, signed_bytes[len(plaintext) :])

            # 3. Unsigned + encrypted mode (pads raw payload to 32B page boundary).
            raw_unaligned = b"\x5a" * 50
            unaligned_in = root / "raw50.bin"
            unaligned_in.write_bytes(raw_unaligned)
            hex_uenc = root / "slotA_uenc.hex"
            with redirect_stdout(io.StringIO()):
                _expect_eq(
                    stager.main(
                        [
                            "--payload",
                            str(unaligned_in),
                            "--slot",
                            "a",
                            "--encrypt-pubkey",
                            str(pub_pem),
                            "--out",
                            str(hex_uenc),
                        ]
                    ),
                    0,
                )
            mem_u = _parse_ihex(hex_uenc.read_text("ascii"))
            expected_padded = raw_unaligned + b"\xff" * 14
            u_blob = _read_span(mem_u, slot_a, len(expected_padded) + enc.ENVELOPE_BYTES)
            _expect_eq(
                enc.decrypt_body(
                    u_blob[: len(expected_padded)], u_blob[len(expected_padded) :], dev_priv
                ),
                expected_padded,
            )

            # 4. --enc-seed without --encrypt-pubkey fails cleanly.
            _expect_eq(
                stager.main(
                    [
                        "--payload",
                        str(plain_in),
                        "--slot",
                        "a",
                        "--enc-seed",
                        TEST_SEED_A,
                        "--out",
                        str(root / "bad.hex"),
                    ]
                ),
                2,
            )

    def test_sign_and_merge_encrypted_and_backward_compat(self) -> None:
        """sign_and_merge.py signs plaintext first, encrypts when asked, and tampers cleanly."""
        sam = _load_script_module("sign_and_merge", SIGN_AND_MERGE_SCRIPT)
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            dev_priv, pub_pem, _, _ = _provision_device_keys(root)
            rot_priv, rot_pub = _make_rot_keypair(root)
            mock_objcopy, mock_merge = _make_mock_objcopy_and_merge(root)

            # Construct synthetic NS body with valid .ns_rot_header ("NSR1" + body_len) at 0x40.
            ns_raw = bytearray(hashlib.sha256(b"ns-body").digest() * 6)  # 192 B (< 256 B padded)
            struct.pack_into(
                "<2I",
                ns_raw,
                sam.NS_ROT_HEADER_OFFSET,
                sam.NS_ROT_HEADER_MAGIC,
                TEST_NS_BODY_LEN,
            )
            expected_padded_ns = bytes(ns_raw) + b"\x00" * (TEST_NS_BODY_LEN - len(ns_raw))

            ns_elf = root / "ns.elf"
            ns_elf.write_bytes(bytes(ns_raw))
            sec_hex = root / "sec.hex"
            sec_hex.write_text(":00000001FF\n", encoding="ascii")

            # 1. Encrypted genuine + tampered round-trip.
            out_dir = root / "enc_out"
            out_dir.mkdir()
            out_gen = out_dir / "genuine.hex"
            out_tmp = out_dir / "tampered.hex"
            with redirect_stdout(io.StringIO()):
                _expect_eq(
                    sam.main(
                        [
                            "--secure-hex",
                            str(sec_hex),
                            "--ns-elf",
                            str(ns_elf),
                            "--objcopy",
                            str(mock_objcopy),
                            "--rot-sign",
                            str(ROT_SIGN_SCRIPT),
                            "--merge",
                            str(mock_merge),
                            "--out-genuine",
                            str(out_gen),
                            "--out-tampered",
                            str(out_tmp),
                            "--key",
                            str(rot_priv),
                            "--encrypt-pubkey",
                            str(pub_pem),
                            "--enc-seed",
                            TEST_SEED_A,
                        ]
                    ),
                    0,
                )

            total_enc_len = TEST_NS_BODY_LEN + enc.ENVELOPE_BYTES + enc.ROT_TRAILER_BYTES
            gen_mem = _parse_ihex(out_gen.read_text("ascii"))
            gen_blob = _read_span(gen_mem, sam.NS_LOAD_ADDR_DEFAULT, total_enc_len)
            _expect(gen_blob[:TEST_NS_BODY_LEN] != expected_padded_ns, "NS body must be encrypted")
            recovered_ns, _ = enc.decrypt_signed_image(gen_blob, dev_priv, rot_pubkey_pem=rot_pub)
            _expect_eq(recovered_ns, expected_padded_ns)

            tmp_mem = _parse_ihex(out_tmp.read_text("ascii"))
            tmp_blob = _read_span(tmp_mem, sam.NS_LOAD_ADDR_DEFAULT, total_enc_len)
            _expect_nonzero_exit(
                lambda: enc.decrypt_signed_image(tmp_blob, dev_priv, rot_pubkey_pem=rot_pub)
            )

            # 2. Backward compatibility: plaintext mode without --encrypt-pubkey.
            plain_dir = root / "plain_out"
            plain_dir.mkdir()
            p_gen = plain_dir / "genuine.hex"
            p_tmp = plain_dir / "tampered.hex"
            with redirect_stdout(io.StringIO()):
                _expect_eq(
                    sam.main(
                        [
                            "--secure-hex",
                            str(sec_hex),
                            "--ns-elf",
                            str(ns_elf),
                            "--objcopy",
                            str(mock_objcopy),
                            "--rot-sign",
                            str(ROT_SIGN_SCRIPT),
                            "--merge",
                            str(mock_merge),
                            "--out-genuine",
                            str(p_gen),
                            "--out-tampered",
                            str(p_tmp),
                            "--key",
                            str(rot_priv),
                        ]
                    ),
                    0,
                )
            p_mem = _parse_ihex(p_gen.read_text("ascii"))
            p_blob = _read_span(
                p_mem, sam.NS_LOAD_ADDR_DEFAULT, TEST_NS_BODY_LEN + enc.ROT_TRAILER_BYTES
            )
            _expect_eq(p_blob[:TEST_NS_BODY_LEN], expected_padded_ns)
            enc.verify_rot1_trailer(
                p_blob[:TEST_NS_BODY_LEN], p_blob[TEST_NS_BODY_LEN:], rot_pubkey_pem=rot_pub
            )

            # 3. Graceful degrade without signing key prints --encrypt-pubkey in recipe.
            deg_dir = root / "deg_out"
            deg_dir.mkdir()
            buf = io.StringIO()
            with redirect_stdout(buf):
                _expect_eq(
                    sam.main(
                        [
                            "--secure-hex",
                            str(sec_hex),
                            "--ns-elf",
                            str(ns_elf),
                            "--objcopy",
                            str(mock_objcopy),
                            "--rot-sign",
                            str(ROT_SIGN_SCRIPT),
                            "--merge",
                            str(mock_merge),
                            "--out-genuine",
                            str(deg_dir / "g.hex"),
                            "--out-tampered",
                            str(deg_dir / "t.hex"),
                            "--encrypt-pubkey",
                            str(pub_pem),
                        ]
                    ),
                    0,
                )
            _expect(
                "--encrypt-pubkey" in buf.getvalue(),
                "degrade recipe must include encrypt flag",
            )

            # 4. --enc-seed without --encrypt-pubkey rejected.
            _expect_nonzero_exit(
                lambda: sam.main(
                    [
                        "--secure-hex",
                        str(sec_hex),
                        "--ns-elf",
                        str(ns_elf),
                        "--objcopy",
                        str(mock_objcopy),
                        "--rot-sign",
                        str(ROT_SIGN_SCRIPT),
                        "--merge",
                        str(mock_merge),
                        "--out-genuine",
                        str(deg_dir / "g2.hex"),
                        "--out-tampered",
                        str(deg_dir / "t2.hex"),
                        "--enc-seed",
                        TEST_SEED_A,
                    ]
                )
            )

    def test_cli_symlink_refusal_secret_mode_crlf_and_missing_inputs(self) -> None:
        """CLI refuses symlink --out, writes decrypted output 0600, handles CRLF PEM."""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            dev_priv, pub_pem, _, _ = _provision_device_keys(root)
            crlf_pub = root / "pub_crlf.pem"
            crlf_pub.write_bytes(pub_pem.read_bytes().replace(b"\n", b"\r\n"))
            _expect_eq(enc.load_device_pubkey(crlf_pub), enc.load_device_pubkey(pub_pem))

            plain_in = root / "plain.bin"
            plain_in.write_bytes(bytes(range(64)))
            victim = root / "victim.bin"
            victim.write_bytes(b"UNCHANGED")
            enc_link = root / "enc_link.bin"
            enc_link.symlink_to(victim)

            _expect_nonzero_exit(
                lambda: enc.main(
                    [
                        "encrypt",
                        "--in",
                        str(plain_in),
                        "--out",
                        str(enc_link),
                        "--pubkey",
                        str(crlf_pub),
                    ]
                )
            )
            _expect_eq(victim.read_bytes(), b"UNCHANGED")

            enc_out = root / "nested" / "img.enc"
            dec_out = root / "nested2" / "img.dec"
            with redirect_stdout(io.StringIO()):
                _expect_eq(
                    enc.main(
                        [
                            "encrypt",
                            "--in",
                            str(plain_in),
                            "--out",
                            str(enc_out),
                            "--pubkey",
                            str(crlf_pub),
                        ]
                    ),
                    0,
                )
                _expect_eq(
                    enc.main(
                        [
                            "decrypt",
                            "--in",
                            str(enc_out),
                            "--out",
                            str(dec_out),
                            "--priv-pem",
                            str(dev_priv),
                        ]
                    ),
                    0,
                )
            _expect_eq(dec_out.read_bytes(), plain_in.read_bytes())
            _expect_eq(stat.S_IMODE(dec_out.stat().st_mode), enc.SECRET_FILE_MODE)

            dec_link = root / "dec_link.bin"
            dec_link.symlink_to(victim)
            _expect_nonzero_exit(
                lambda: enc.main(
                    [
                        "decrypt",
                        "--in",
                        str(enc_out),
                        "--out",
                        str(dec_link),
                        "--priv-pem",
                        str(dev_priv),
                    ]
                )
            )
            _expect_eq(victim.read_bytes(), b"UNCHANGED")

            _expect_nonzero_exit(
                lambda: enc.main(
                    [
                        "encrypt",
                        "--in",
                        str(root / "missing.bin"),
                        "--out",
                        str(root / "out.enc"),
                        "--pubkey",
                        str(pub_pem),
                    ]
                )
            )
            _expect_nonzero_exit(
                lambda: enc.main(
                    [
                        "decrypt",
                        "--in",
                        str(enc_out),
                        "--out",
                        str(root / "out.dec"),
                        "--priv-pem",
                        str(dev_priv),
                        "--signed",
                        "--rot-pubkey-pem",
                        str(root / "missing_rot.pem"),
                    ]
                )
            )


if __name__ == "__main__":
    unittest.main()
