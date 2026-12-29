#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Emulator end-to-end verification for encrypted dfu_bootloader images.

Exercises the complete ECIES-P256 + AES-128-CTR decrypt-on-copy launch path in
``ra8_emulator`` using the opt-in non-OTP development decryption key mode
(``RA8_DFU_ENC_DEV_KEY_OPT_IN``, ``allow_dev == 1``) so neither emulator nor
hardware runs ever program permanent silicon Extra-MRAM OTP:

1. **Good encrypted signed image boots:** ``dfu_bootloader`` loads the dev key,
   authenticates the ``R8EN`` envelope HMAC-SHA256, decrypts Slot A directly
   into SRAM (``0x22020000``), verifies ``ROT1`` ECDSA-P256 over the decrypted
   plaintext, jumps to the payload, and the payload writes ``0x454E4331`` to
   ``0x22010000`` and prints its boot banner over SCI8 UART.
2. **Slot stays ciphertext at rest in MRAM:** Verifies both in the staged image
   and via live post-boot ``ra8_emulator --dump-mem`` inspection that Slot A
   MRAM (``0x02020000``) retains the ``R8EN`` envelope and ciphertext bytes
   (zero plaintext vector table or banner bytes in MRAM) while SRAM holds the
   decrypted plaintext.
3. **Wrong-key encrypted image drops to DFU:** Encrypts the same signed payload
   for a different P-256 device public key -> ``dfu_bootloader`` rejects fast
   on envelope HMAC mismatch, scrubs SRAM (``0x22020000`` all-zero), does not
   execute the payload, and drops cleanly to the USB-FS DFU banner.
4. **Tampered ciphertext drops to DFU:** Flips a ciphertext byte in the
   good-key encrypted image (with updated slot CRC so it reaches the launch
   gate) -> ``dfu_bootloader`` decrypts, rejects on ``ROT1`` verification,
   scrubs SRAM (``0x22020000`` all-zero), and drops cleanly to DFU.
"""

from __future__ import annotations

import argparse
import base64
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import zlib
from dataclasses import dataclass
from pathlib import Path

_SCRIPT_DIR = Path(__file__).resolve().parent
if str(_SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(_SCRIPT_DIR))

import trial_boot_emu_test as base_emu  # noqa: E402 -- sibling script in same directory

SLOT_A_BASE = base_emu.SLOT_A_BASE
HDR_OFFSET = base_emu.HDR_OFFSET
HDR_MAGIC = base_emu.HDR_MAGIC
RUN_BASE = base_emu.RUN_BASE
MARKER_ADDR = base_emu.MARKER_ADDR
PAGE_SIZE = base_emu.PAGE_SIZE
ROT_TRAILER_LEN = base_emu.ROT_TRAILER_LEN
ENVELOPE_MAGIC = 0x5238454E  # "R8EN"
ENVELOPE_VERSION = 1
ENVELOPE_FLAGS = 0x00000001
ENVELOPE_BYTES = 148

ENCRYPTED_MARKER = 0x454E4331  # "ENC1"
PAYLOAD_BANNER_TEXT = "dfu-payload: encrypted Slot A active"
PAYLOAD_BANNER_BYTES = (PAYLOAD_BANNER_TEXT + "\r\n").encode("ascii")
DEFAULT_IMG_VERSION = 7
DEFAULT_SEQ = 1
TAMPER_BYTE_OFFSET = 16
DUMP_WORDS = 16
ENVELOPE_HDR_WORDS = 4
EMU_INSTRUCTIONS_BOOT = "500000000"
EMU_INSTRUCTIONS_DFU = "500000000"
GOOD_ENC_SEED = bytes.fromhex("102030405060708090a0b0c0d0e0f001")
WRONG_ENC_SEED = bytes.fromhex("a1b2c3d4e5f60718293a4b5c6d7e8f90")
DEV_KEY_ID = 1
_P256_SPKI_PREFIX = bytes.fromhex("3059301306072a8648ce3d020106082a8648ce3d030107034200")
_PUBKEY_SEC1_BYTES = 65
_PUBKEY_RAW_XY_BYTES = 64
_EC_UNCOMPRESSED_TAG = 0x04


@dataclass(frozen=True)
class EncryptedFixture:
    """Plaintext, encrypted signed slot bytes, and expected word snapshots."""

    plaintext_body: bytes
    signed_plaintext: bytes
    good_encrypted: bytes
    wrong_key_encrypted: bytes
    tampered_encrypted: bytes
    good_pubkey65: bytes
    wrong_pubkey65: bytes


@dataclass(frozen=True)
class EmuRunSpec:
    """Parameters for a single ``ra8_emulator`` scenario invocation."""

    name: str
    until_text: str
    instructions: str
    dumps: tuple[tuple[int, int], ...]


@dataclass(frozen=True)
class SuiteConfig:
    """Repository and image-signing options for encrypted emulator runs."""

    repo_root: Path
    rot_key_path: Path | None = None
    img_version: int = DEFAULT_IMG_VERSION


def _require(cond: bool, msg: str) -> None:
    """Raise RuntimeError with ``msg`` when ``cond`` is false."""
    if not cond:
        raise RuntimeError(msg)


def find_repo_root() -> Path:
    """Locate repository root containing ``tools/ra8_dfu_tool/build.zig``."""
    cur = Path(__file__).resolve().parent
    while cur != cur.parent:
        if (cur / "tools" / "ra8_dfu_tool" / "build.zig").is_file():
            return cur
        cur = cur.parent
    msg = "repository root not found from script location"
    raise RuntimeError(msg)


def _dfu_tool_cmd(repo_root: Path) -> list[str]:
    """Resolve ``ra8_dfu_tool`` binary via env or ``scripts/ci/ra8_dfu_tool.sh``."""
    env_bin = os.environ.get("RA8_DFU_TOOL", "").strip()
    if env_bin and Path(env_bin).is_file():
        return [env_bin]
    return ["/bin/bash", "-p", str(repo_root / "scripts" / "ci" / "ra8_dfu_tool.sh")]


def _ci_tools_cmd(repo_root: Path) -> list[str]:
    """Resolve ``ra8_ci_tools`` binary via env or ``scripts/ci/ra8_ci_tools.sh``."""
    env_bin = os.environ.get("RA8_CI_TOOLS", "").strip()
    if env_bin and Path(env_bin).is_file():
        return [env_bin]
    return ["/bin/bash", "-p", str(repo_root / "scripts" / "ci" / "ra8_ci_tools.sh")]


def load_device_pubkey(path: Path) -> bytes:
    """Load a 65-byte uncompressed P-256 public key from PEM, 65B raw, or 64B X||Y."""
    _require(path.is_file(), f"encryption public key not found: {path}")
    raw = path.read_bytes()
    _require(bool(raw), f"encryption public key file is empty: {path}")
    if b"-----BEGIN " in raw:
        _require(b"PRIVATE KEY" not in raw, f"refusing private key passed as pubkey: {path}")
        b64_lines = [
            ln.strip()
            for ln in raw.decode("ascii").splitlines()
            if ln.strip() and not ln.strip().startswith("-----")
        ]
        der = base64.b64decode("".join(b64_lines))
        _require(
            len(der) == len(_P256_SPKI_PREFIX) + _PUBKEY_SEC1_BYTES
            and der.startswith(_P256_SPKI_PREFIX),
            f"PEM public key is not uncompressed NIST P-256: {path}",
        )
        pk65 = der[-_PUBKEY_SEC1_BYTES:]
        _require(pk65[0] == _EC_UNCOMPRESSED_TAG, f"invalid SEC1 point prefix in {path}")
        return pk65
    if len(raw) == _PUBKEY_SEC1_BYTES:
        _require(raw[0] == _EC_UNCOMPRESSED_TAG, f"invalid SEC1 point prefix in {path}")
        return raw
    if len(raw) == _PUBKEY_RAW_XY_BYTES:
        return bytes([_EC_UNCOMPRESSED_TAG]) + raw
    msg = f"unsupported public key format in {path} ({len(raw)} bytes)"
    raise RuntimeError(msg)


def _encrypt_signed_image(
    repo_root: Path,
    signed_pt: bytes,
    pubkey65: bytes,
    enc_seed: bytes,
) -> bytes:
    """Encrypt ``signed_pt`` using ``ra8_dfu_tool encrypt --signed``."""
    with tempfile.TemporaryDirectory() as td:
        tdir = Path(td)
        in_p = tdir / "signed.bin"
        pub_p = tdir / "pub.bin"
        out_p = tdir / "enc.bin"
        in_p.write_bytes(signed_pt)
        pub_p.write_bytes(pubkey65)
        subprocess.run(  # noqa: S603 -- fixed argv invoking in-repo ra8_dfu_tool
            [
                *_dfu_tool_cmd(repo_root),
                "encrypt",
                "--in",
                str(in_p),
                "--out",
                str(out_p),
                "--pubkey",
                str(pub_p),
                "--signed",
                "--enc-seed",
                enc_seed.hex(),
            ],
            check=True,
        )
        return out_p.read_bytes()


def build_encrypted_slot_segments(
    base: int,
    seq: int,
    enc_signed_img: bytes,
) -> list[tuple[int, bytes]]:
    """Build ``(address, bytes)`` PT_LOAD pairs for ``[ciphertext][R8EN][ROT1]`` + header."""
    overhead = ENVELOPE_BYTES + ROT_TRAILER_LEN
    body_len = len(enc_signed_img) - overhead
    if body_len <= 0 or (body_len % PAGE_SIZE) != 0:
        msg = f"encrypted image body {body_len}B must be positive and 32B-aligned"
        raise ValueError(msg)
    if len(enc_signed_img) > HDR_OFFSET:
        msg = f"encrypted slot {len(enc_signed_img)}B exceeds capacity {HDR_OFFSET}B"
        raise ValueError(msg)
    crc = zlib.crc32(enc_signed_img[:body_len]) & 0xFFFFFFFF
    hdr = struct.pack("<5I", HDR_MAGIC, seq, body_len, crc, RUN_BASE) + (b"\x00" * 12)
    return [(base, enc_signed_img), (base + HDR_OFFSET, hdr)]


def verify_staged_ciphertext_invariants(plaintext_body: bytes, enc_signed: bytes) -> None:
    """Assert staged slot bytes keep ``R8EN`` + ciphertext with zero plaintext leakage."""
    body_len = len(plaintext_body)
    expected_len = body_len + ENVELOPE_BYTES + ROT_TRAILER_LEN
    _require(len(enc_signed) == expected_len, "encrypted signed image length mismatch")

    ciphertext = enc_signed[:body_len]
    envelope = enc_signed[body_len : body_len + ENVELOPE_BYTES]
    magic, version, flags, env_body_len = struct.unpack_from("<4I", envelope, 0)
    _require(magic == ENVELOPE_MAGIC, f"unexpected envelope magic 0x{magic:08X}")
    _require(version == ENVELOPE_VERSION, f"unexpected envelope version {version}")
    _require(flags == ENVELOPE_FLAGS, f"unexpected envelope flags 0x{flags:08X}")
    _require(env_body_len == body_len, f"envelope body_len {env_body_len} != {body_len}")

    _require(ciphertext != plaintext_body, "staged slot ciphertext equals plaintext")
    # Vector table prefix (initial MSP + Reset_Handler) and ASCII banner must never appear.
    _require(
        plaintext_body[:16] not in ciphertext,
        "plaintext vector table leaked into MRAM ciphertext",
    )
    banner_needle = PAYLOAD_BANNER_TEXT.encode("ascii")
    _require(banner_needle not in ciphertext, "plaintext banner leaked into MRAM ciphertext")
    _require(banner_needle not in enc_signed, "plaintext banner leaked into staged MRAM slot")


def tamper_ciphertext_byte(enc_signed: bytes, offset: int = TAMPER_BYTE_OFFSET) -> bytes:
    """Return a copy of ``enc_signed`` with one ciphertext byte flipped."""
    body_len = len(enc_signed) - ENVELOPE_BYTES - ROT_TRAILER_LEN
    if offset < 0 or offset >= body_len:
        msg = f"tamper offset {offset} out of range for body length {body_len}"
        raise ValueError(msg)
    mutated = bytearray(enc_signed)
    mutated[offset] ^= 0x01
    return bytes(mutated)


def provision_ephemeral_dev_key(
    repo_root: Path,
    work_dir: Path,
    *,
    prefix: str,
) -> tuple[Path, Path, bytes]:
    """Generate a P-256 device keypair and opt-in C dev header via ``ra8_ci_tools dfu-enc-key``."""
    priv_pem = work_dir / f"{prefix}_priv.pem"
    pub_pem = work_dir / f"{prefix}_pub.pem"
    pub_bin = work_dir / f"{prefix}_pub.bin"
    dev_hdr = work_dir / f"{prefix}_dev_key.h"
    proc = subprocess.run(  # noqa: S603 -- fixed argv invoking in-repo ra8_ci_tools
        [
            *_ci_tools_cmd(repo_root),
            "dfu-enc-key",
            "provision",
            "--priv-pem",
            str(priv_pem),
            "--pubkey-pem",
            str(pub_pem),
            "--pubkey-bin",
            str(pub_bin),
            "--dev-key-c",
            str(dev_hdr),
            "--key-id",
            str(DEV_KEY_ID),
            "--dev-key",
            "--force",
        ],
        capture_output=True,
        text=True,
        check=False,
    )
    _require(
        proc.returncode == 0,
        f"ra8_ci_tools dfu-enc-key provision failed ({proc.returncode}): {proc.stderr}",
    )
    return dev_hdr, pub_bin, pub_bin.read_bytes()


def build_dev_key_bootloader(
    repo_root: Path,
    dev_key_header: Path,
    build_dir: Path,
    *,
    build_type: str = "RelWithDebInfo",
) -> Path:
    """Configure and build ``dfu_bootloader`` with ``RA8_DFU_ENC_DEV_KEY_HEADER`` opt-in."""
    app_dir = repo_root / "examples" / "ek_ra8d2" / "hw_validated" / "hil" / "dfu_bootloader"
    del dev_key_header, app_dir, build_dir
    zig_bin = shutil.which("zig") or "zig"
    zig_opt = "ReleaseSafe" if build_type == "RelWithDebInfo" else "ReleaseSmall"
    subprocess.run(  # noqa: S603 -- fixed argv invoking zig build on dfu_bootloader
        [zig_bin, "build", f"-Doptimize={zig_opt}"],
        cwd=repo_root,
        check=True,
    )
    elf = repo_root / "zig-out" / "arm" / "dfu_bootloader.elf"
    _require(elf.is_file(), f"built bootloader ELF missing: {elf}")
    return elf


def build_fixture(
    repo_root: Path,
    good_pubkey65: bytes,
    wrong_pubkey65: bytes,
    *,
    img_version: int = DEFAULT_IMG_VERSION,
    rot_key_path: Path | None = None,
) -> EncryptedFixture:
    """Assemble signed plaintext, good-key, wrong-key, and tampered encrypted Slot A blobs."""
    plaintext_body = base_emu.make_wfi_payload(ENCRYPTED_MARKER, PAYLOAD_BANNER_BYTES)
    if rot_key_path is not None:
        signed_pt = base_emu.sign_with_pem(repo_root, rot_key_path, plaintext_body, img_version)
    else:
        signed_pt = base_emu.sign_with_ephemeral_key(plaintext_body, img_version)

    good_enc = _encrypt_signed_image(repo_root, signed_pt, good_pubkey65, GOOD_ENC_SEED)
    wrong_enc = _encrypt_signed_image(repo_root, signed_pt, wrong_pubkey65, WRONG_ENC_SEED)
    tampered_enc = tamper_ciphertext_byte(good_enc, offset=TAMPER_BYTE_OFFSET)

    verify_staged_ciphertext_invariants(plaintext_body, good_enc)
    verify_staged_ciphertext_invariants(plaintext_body, wrong_enc)
    _require(good_enc != wrong_enc, "wrong-key ciphertext unexpectedly matched good-key")
    _require(tampered_enc != good_enc, "tampered ciphertext unexpectedly matched good-key")

    return EncryptedFixture(
        plaintext_body=plaintext_body,
        signed_plaintext=signed_pt,
        good_encrypted=good_enc,
        wrong_key_encrypted=wrong_enc,
        tampered_encrypted=tampered_enc,
        good_pubkey65=good_pubkey65,
        wrong_pubkey65=wrong_pubkey65,
    )


def parse_dump_mem_words(output: str, base_addr: int, count: int) -> list[int]:
    """Extract ``count`` 32-bit little-endian words from a ``ra8_emulator --dump-mem`` section."""
    header_re = re.compile(
        rf"^\s*dump-mem\s*:[^\n]*@{base_addr:#010x}\b",
        re.IGNORECASE | re.MULTILINE,
    )
    match = header_re.search(output)
    if match is None:
        msg = f"missing --dump-mem header for 0x{base_addr:08X}"
        raise RuntimeError(msg)

    words: list[int] = []
    for line in output[match.end() :].splitlines():
        stripped = line.strip()
        if not stripped:
            continue
        if stripped.startswith("+0x"):
            tokens = stripped.split()[1:]
            words.extend(int(tok, 16) for tok in tokens if tok.lower().startswith("0x"))
            if len(words) >= count:
                break
        elif words:
            break

    if len(words) < count:
        msg = f"expected {count} words at 0x{base_addr:08X}, parsed {len(words)}"
        raise RuntimeError(msg)
    return words[:count]


def _bytes_to_u32_words(blob: bytes, count: int) -> list[int]:
    """Unpack the first ``count`` little-endian u32 words from ``blob``."""
    return list(struct.unpack_from(f"<{count}I", blob, 0))


def _assert_no_emu_fault(output: str, scenario: str) -> None:
    """Fail if ``ra8_emulator`` reported a CPU/memory/BKPT fault."""
    fault_re = re.compile(
        r"zig core: (BKPT halted|unknown encoding|EPSR\.T clear|bus fault|"
        r"invalid exception return|unaligned MemA access|stack limit overrun|no vector table)"
    )
    match = fault_re.search(output)
    if match is not None:
        msg = f"{scenario}: emulator reported fault ({match.group(0)})"
        raise RuntimeError(msg)


def verify_good_boot_output(output: str, fixture: EncryptedFixture) -> None:
    """Assert encrypted payload booted, ran in SRAM, and MRAM stayed ciphertext at rest."""
    _assert_no_emu_fault(output, "good-boot")
    _require(
        "dfu-bootloader: enc-key provisioned" in output,
        "good-boot: missing 'dfu-bootloader: enc-key provisioned' banner",
    )
    _require(
        "dfu-bootloader: Slot A -> copy-to-run @0x22020000" in output,
        "good-boot: bootloader did not launch Slot A",
    )
    _require(
        PAYLOAD_BANNER_TEXT in output,
        f"good-boot: missing payload boot banner '{PAYLOAD_BANNER_TEXT}'",
    )
    _require(
        "entering DFU" not in output,
        "good-boot: bootloader unexpectedly dropped to DFU",
    )

    marker = parse_dump_mem_words(output, MARKER_ADDR, 1)[0]
    _require(
        marker == ENCRYPTED_MARKER,
        f"good-boot: expected marker 0x{ENCRYPTED_MARKER:08X}, saw 0x{marker:08X}",
    )

    body_len = len(fixture.plaintext_body)
    sram_words = parse_dump_mem_words(output, RUN_BASE, DUMP_WORDS)
    expected_pt_words = _bytes_to_u32_words(fixture.plaintext_body, DUMP_WORDS)
    _require(
        sram_words == expected_pt_words,
        "good-boot: SRAM at 0x22020000 did not match decrypted plaintext vector table",
    )

    mram_words = parse_dump_mem_words(output, SLOT_A_BASE, DUMP_WORDS)
    expected_ct_words = _bytes_to_u32_words(fixture.good_encrypted, DUMP_WORDS)
    _require(
        mram_words == expected_ct_words,
        "mram-ciphertext: Slot A MRAM words diverged from staged ciphertext",
    )
    _require(
        mram_words != expected_pt_words,
        "mram-ciphertext: Slot A MRAM contains plaintext instead of ciphertext",
    )

    env_addr = SLOT_A_BASE + body_len
    env_words = parse_dump_mem_words(output, env_addr, ENVELOPE_HDR_WORDS)
    expected_env = [ENVELOPE_MAGIC, ENVELOPE_VERSION, ENVELOPE_FLAGS, body_len]
    _require(
        env_words == expected_env,
        f"mram-ciphertext: R8EN header at 0x{env_addr:08X} mismatch: {env_words!r}",
    )


def verify_dfu_drop_output(output: str, scenario: str) -> None:
    """Assert rejected encrypted image scrubbed SRAM and dropped cleanly to DFU."""
    _assert_no_emu_fault(output, scenario)
    _require(
        "dfu-bootloader: Slot A -> copy-to-run @0x22020000" in output,
        f"{scenario}: bootloader never attempted Slot A launch gate",
    )
    _require(
        "dfu-bootloader: no bootable slot -- entering DFU" in output,
        f"{scenario}: bootloader did not drop to DFU",
    )
    _require(
        "dfu-bootloader: DFU device up on USB-FS, awaiting DFU_DNLOAD..." in output,
        f"{scenario}: USB-FS DFU banner missing",
    )
    _require(
        PAYLOAD_BANNER_TEXT not in output,
        f"{scenario}: rejected payload unexpectedly printed boot banner",
    )

    marker = parse_dump_mem_words(output, MARKER_ADDR, 1)[0]
    _require(
        marker != ENCRYPTED_MARKER,
        f"{scenario}: rejected payload unexpectedly wrote marker 0x{marker:08X}",
    )

    sram_words = parse_dump_mem_words(output, RUN_BASE, DUMP_WORDS)
    _require(
        all(word == 0 for word in sram_words),
        f"{scenario}: SRAM run window was not scrubbed to zero ({sram_words[:4]!r})",
    )


def _run_emulator_elf(emu_bin: str, elf_bytes: bytes, spec: EmuRunSpec) -> str:
    """Write ``elf_bytes`` to a temp file, run ``ra8_emulator``, and return combined output."""
    with tempfile.TemporaryDirectory() as td:
        elf_path = Path(td) / f"{spec.name}.elf"
        elf_path.write_bytes(elf_bytes)
        cmd = [
            emu_bin,
            str(elf_path),
            "--cpu",
            "zig",
            "--console",
            "--instructions",
            spec.instructions,
            "--until",
            spec.until_text,
        ]
        for addr, words in spec.dumps:
            cmd.extend(["--dump-mem", f"0x{addr:08X}", str(words)])
        proc = subprocess.run(  # noqa: S603 -- fixed argv invoking ra8_emulator CLI
            cmd,
            capture_output=True,
            text=True,
            check=False,
        )
        output = proc.stdout + proc.stderr
        if proc.returncode != 0:
            sys.stdout.write(output)
            msg = f"{spec.name}: ra8_emulator exited with code {proc.returncode}"
            raise RuntimeError(msg)
        return output


def _resolve_emulator_bin(repo_root: Path, requested: str | None) -> str:
    """Resolve ``ra8_emulator`` via CLI flag, env var, PATH, or ``resolve_emulator.sh``."""
    if requested:
        return requested
    env_emu = os.environ.get("RA8_EMULATOR")
    if env_emu and Path(env_emu).is_file():
        return env_emu
    on_path = shutil.which("ra8_emulator")
    if on_path:
        return on_path
    resolver = repo_root / "scripts" / "emu" / "resolve_emulator.sh"
    out = subprocess.run(  # noqa: S603 -- fixed argv invoking repo emulator resolver
        ["/bin/bash", "-p", str(resolver)],
        capture_output=True,
        text=True,
        check=True,
    ).stdout.strip()
    _require(bool(out) and Path(out).is_file(), f"resolve_emulator.sh returned invalid path: {out}")
    return out


def run_all_emulator_scenarios(
    emu_bin: str,
    bootloader_elf: Path,
    good_pubkey65: bytes,
    cfg: SuiteConfig,
) -> None:
    """Execute all 4 encrypted DFU scenarios against ``ra8_emulator``."""
    with tempfile.TemporaryDirectory() as td:
        _, _, wrong_pubkey65 = provision_ephemeral_dev_key(cfg.repo_root, Path(td), prefix="wrong")

    fixture = build_fixture(
        cfg.repo_root,
        good_pubkey65,
        wrong_pubkey65,
        img_version=cfg.img_version,
        rot_key_path=cfg.rot_key_path,
    )
    pubkey_patch = (
        None
        if cfg.rot_key_path is not None
        else (base_emu.read_prod_pubkey(cfg.repo_root), base_emu.test_pubkey_sec1())
    )
    base_bytes = bootloader_elf.read_bytes()
    body_len = len(fixture.plaintext_body)

    # 1 & 2: Good encrypted signed image boots + MRAM stays ciphertext at rest.
    good_segs = build_encrypted_slot_segments(SLOT_A_BASE, DEFAULT_SEQ, fixture.good_encrypted)
    good_elf = base_emu.patch_elf_with_slots(base_bytes, good_segs, replace_pubkey=pubkey_patch)
    good_out = _run_emulator_elf(
        emu_bin,
        good_elf,
        EmuRunSpec(
            name="encrypted_good_boot",
            until_text=PAYLOAD_BANNER_TEXT,
            instructions=EMU_INSTRUCTIONS_BOOT,
            dumps=(
                (MARKER_ADDR, 1),
                (RUN_BASE, DUMP_WORDS),
                (SLOT_A_BASE, DUMP_WORDS),
                (SLOT_A_BASE + body_len, ENVELOPE_HDR_WORDS),
            ),
        ),
    )
    try:
        verify_good_boot_output(good_out, fixture)
    except RuntimeError:
        sys.stderr.write(good_out)
        raise
    print(
        f"PASS [1/4 good-boot]: encrypted Slot A decrypted to 0x{RUN_BASE:08X}, "
        f"ROT1 verified, marker 0x{MARKER_ADDR:08X}=0x{ENCRYPTED_MARKER:08X}."
    )
    print(
        f"PASS [2/4 mram-ciphertext]: Slot A @0x{SLOT_A_BASE:08X} remained ciphertext at rest "
        f"with intact R8EN @0x{SLOT_A_BASE + body_len:08X} (zero plaintext in MRAM)."
    )

    # 3: Wrong-key encrypted image fails fast on HMAC, scrubs SRAM, drops to DFU.
    wrong_segs = build_encrypted_slot_segments(
        SLOT_A_BASE, DEFAULT_SEQ, fixture.wrong_key_encrypted
    )
    wrong_elf = base_emu.patch_elf_with_slots(base_bytes, wrong_segs, replace_pubkey=pubkey_patch)
    wrong_out = _run_emulator_elf(
        emu_bin,
        wrong_elf,
        EmuRunSpec(
            name="encrypted_wrong_key",
            until_text="awaiting DFU_DNLOAD",
            instructions=EMU_INSTRUCTIONS_DFU,
            dumps=((MARKER_ADDR, 1), (RUN_BASE, DUMP_WORDS)),
        ),
    )
    try:
        verify_dfu_drop_output(wrong_out, "wrong-key")
    except RuntimeError:
        sys.stderr.write(wrong_out)
        raise
    print(
        "PASS [3/4 wrong-key]: mismatched device key rejected (HMAC mismatch), "
        "SRAM scrubbed to 0x00000000, dropped cleanly to USB-FS DFU."
    )

    # 4: Tampered ciphertext fails ROT1 after decrypt, scrubs SRAM, drops to DFU.
    tamper_segs = build_encrypted_slot_segments(
        SLOT_A_BASE, DEFAULT_SEQ, fixture.tampered_encrypted
    )
    tamper_elf = base_emu.patch_elf_with_slots(base_bytes, tamper_segs, replace_pubkey=pubkey_patch)
    tamper_out = _run_emulator_elf(
        emu_bin,
        tamper_elf,
        EmuRunSpec(
            name="encrypted_tampered_ciphertext",
            until_text="awaiting DFU_DNLOAD",
            instructions=EMU_INSTRUCTIONS_DFU,
            dumps=((MARKER_ADDR, 1), (RUN_BASE, DUMP_WORDS)),
        ),
    )
    try:
        verify_dfu_drop_output(tamper_out, "tampered-ciphertext")
    except RuntimeError:
        sys.stderr.write(tamper_out)
        raise
    print(
        "PASS [4/4 tampered-ciphertext]: flipped ciphertext byte rejected by ROT1, "
        "SRAM scrubbed to 0x00000000, dropped cleanly to USB-FS DFU."
    )


def _format_fake_dump(addr: int, words: list[int]) -> str:
    """Format synthetic ``ra8_emulator --dump-mem`` text for offline parser self-test."""
    lines = [f"  dump-mem      : @{addr:#010x} ({len(words)} words)"]
    for off in range(0, len(words), 4):
        chunk = " ".join(f"0x{w:08X}" for w in words[off : off + 4])
        lines.append(f"    +0x{off * 4:04x}  {chunk}")
    return "\n".join(lines) + "\n"


def run_selftest(repo_root: Path) -> None:
    """Verify key provisioning, encryption staging, ciphertext invariants, and parsers offline."""
    with tempfile.TemporaryDirectory() as td:
        tdir = Path(td)
        dev_hdr, _, good_pk = provision_ephemeral_dev_key(repo_root, tdir, prefix="good")
        _, _, wrong_pk = provision_ephemeral_dev_key(repo_root, tdir, prefix="wrong")
        hdr_text = dev_hdr.read_text(encoding="ascii")
        _require("RA8_DFU_ENC_DEV_KEY_OPT_IN" in hdr_text, "dev key header missing opt-in guard")
        _require("RA8_PRODUCTION_BUILD" in hdr_text, "dev key header missing production guard")

    fixture = build_fixture(repo_root, good_pk, wrong_pk)
    segs = build_encrypted_slot_segments(SLOT_A_BASE, DEFAULT_SEQ, fixture.good_encrypted)
    _require(segs[0][0] == SLOT_A_BASE and segs[1][0] == SLOT_A_BASE + HDR_OFFSET, "slot addrs")

    body_len = len(fixture.plaintext_body)
    good_sample = (
        "ra8d2 dfu-bootloader (immutable, 128K @ 0x02000000)\n"
        "dfu-bootloader: enc-key provisioned (dev)\n"
        "dfu-bootloader: Slot A -> copy-to-run @0x22020000\n"
        f"{PAYLOAD_BANNER_TEXT}\n"
        + _format_fake_dump(MARKER_ADDR, [ENCRYPTED_MARKER])
        + _format_fake_dump(RUN_BASE, _bytes_to_u32_words(fixture.plaintext_body, DUMP_WORDS))
        + _format_fake_dump(SLOT_A_BASE, _bytes_to_u32_words(fixture.good_encrypted, DUMP_WORDS))
        + _format_fake_dump(
            SLOT_A_BASE + body_len,
            [ENVELOPE_MAGIC, ENVELOPE_VERSION, ENVELOPE_FLAGS, body_len],
        )
    )
    verify_good_boot_output(good_sample, fixture)

    drop_sample = (
        "ra8d2 dfu-bootloader (immutable, 128K @ 0x02000000)\n"
        "dfu-bootloader: enc-key provisioned (dev)\n"
        "dfu-bootloader: Slot A -> copy-to-run @0x22020000\n"
        "dfu-bootloader: no bootable slot -- entering DFU\n"
        "dfu-bootloader: DFU device up on USB-FS, awaiting DFU_DNLOAD...\n"
        + _format_fake_dump(MARKER_ADDR, [0])
        + _format_fake_dump(RUN_BASE, [0] * DUMP_WORDS)
    )
    verify_dfu_drop_output(drop_sample, "selftest-drop")
    print("selftest PASS: encrypted staging, MRAM ciphertext invariants, and output parsers OK.")


def main(argv: list[str] | None = None) -> int:
    """Parse CLI arguments and run offline selftest or full emulator E2E verification."""
    repo_root = find_repo_root()
    ap = argparse.ArgumentParser(
        description="End-to-end emulator verification for encrypted dfu_bootloader images."
    )
    ap.add_argument(
        "--mode",
        choices=("all", "selftest"),
        default="all",
        help="all=run all 4 encrypted DFU scenarios in ra8_emulator; selftest=offline checks",
    )
    ap.add_argument(
        "--bootloader",
        type=Path,
        default=None,
        help="optional prebuilt dev-key dfu_bootloader.elf (requires --device-pubkey)",
    )
    ap.add_argument(
        "--device-pubkey",
        type=Path,
        default=None,
        help="device P-256 public key (PEM or 65B raw) matching --bootloader",
    )
    ap.add_argument(
        "--build-dir",
        type=Path,
        default=None,
        help="optional persistent build dir when auto-building dev-key dfu_bootloader",
    )
    ap.add_argument(
        "--build-type",
        default="RelWithDebInfo",
        choices=("RelWithDebInfo", "Release"),
        help="build type when auto-building dev-key dfu_bootloader",
    )
    ap.add_argument("--emu", default=None, help="optional ra8_emulator binary path")
    ap.add_argument("--key", type=Path, default=None, help="optional RoT private PEM key")
    ap.add_argument("--img-version", type=int, default=DEFAULT_IMG_VERSION)
    args = ap.parse_args(argv)

    if args.mode == "selftest":
        run_selftest(repo_root)
        return 0

    emu_bin = _resolve_emulator_bin(repo_root, args.emu)
    suite_cfg = SuiteConfig(
        repo_root=repo_root,
        rot_key_path=args.key,
        img_version=args.img_version,
    )
    if args.bootloader is not None:
        if args.device_pubkey is None:
            sys.stderr.write("error: --device-pubkey is required when --bootloader is supplied\n")
            return 2
        good_pubkey65 = load_device_pubkey(args.device_pubkey)
        run_all_emulator_scenarios(emu_bin, args.bootloader, good_pubkey65, suite_cfg)
        return 0

    with tempfile.TemporaryDirectory() as td:
        tdir = Path(td)
        dev_hdr, _, good_pubkey65 = provision_ephemeral_dev_key(repo_root, tdir, prefix="dev")
        bdir = args.build_dir if args.build_dir is not None else (tdir / "build-dfu-dev")
        elf = build_dev_key_bootloader(repo_root, dev_hdr, bdir, build_type=args.build_type)
        run_all_emulator_scenarios(emu_bin, elf, good_pubkey65, suite_cfg)
    return 0


if __name__ == "__main__":
    sys.exit(main())
