#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Wrap a raw application binary into a dfu_bootloader slot image.

Produces the body at the slot base plus the 32-byte image header in the slot's
LAST page (slot_base + 0x6EFE0), emitted as an Intel HEX that J-Link `loadfile`
can flash. That stages a slot WITHOUT a USB host -- the bench path for
validating the bootloader's copy-to-run behaviour.

This is NOT the operator path. Operators use dfu-util, and the bootloader
writes the header itself on DFU commit, so that path needs only the body
binary and never this tool.

Copy-to-run is why one image works in either slot: the bootloader copies the
slot body to the fixed SRAM run base (RUN_BASE) and launches it there, so the
IDENTICAL app.bin can be staged to slot a or slot b. The consequence is a hard
requirement on the input -- the application MUST be linked at the SRAM run base
(ORIGIN = RUN_BASE), NOT at a slot base. An image linked at a slot base stages
and flashes cleanly and then faults on launch. See this app's README, "One
image, either slot (copy-to-run)".

When ``--encrypt-pubkey`` is supplied, the image body is encrypted with
AES-128-CTR and its per-image key is wrapped with ECIES-P256 into a 148-byte
``R8EN`` envelope (``scripts/secrets/dfu_image_encrypt.py``). When combined
with ``--signed``, the input ``ROT1`` signature stays strictly over the
plaintext body and is placed after the ``R8EN`` envelope:
``[ciphertext_body][R8EN][ROT1]``, while the slot header's ``img_crc32``
covers the stored ciphertext body ``[slot_base, slot_base + img_len)``.

The header layout and CRC must stay in lock-step with libs/ra8_dfu
(header-last)::

    magic(u32 = 0x52413844) seq(u32) img_len(u32, multiple of 32)
    img_crc32(u32, CRC32 over [slot_base, slot_base + img_len))
    entry(u32 = RUN_BASE) reserved(12 bytes, zero)

CRC32 is the standard reflected zlib polynomial.

Usage:
    python3 examples/ek_ra8d2/hw_validated/hil/dfu_bootloader/scripts/stage_slot_image.py \
        --payload app.bin --slot a [--seq 1] [--signed] \
        [--encrypt-pubkey dev.pub.pem] --out slotA.hex
"""

from __future__ import annotations

import argparse
import importlib.util
import struct
import sys
import zlib
from pathlib import Path
from types import ModuleType

# Bank map -- keep in lock-step with libs/ra8_dfu/inc/ra8_dfu.h.
SLOT_BASE = {"a": 0x02020000, "b": 0x0208F000}
SLOT_SIZE = 0x0006F000
HDR_OFFSET = 0x0006EFE0
HDR_MAGIC = 0x52413844
RUN_BASE = 0x22020000  # k_ra8_dfu_run_base: SRAM copy-to-run / payload link base
PAGE = 0x20


def _load_encrypt_module() -> ModuleType:
    """Locate and import ``scripts/secrets/dfu_image_encrypt.py`` from this repo."""
    for parent in Path(__file__).resolve().parents:
        candidate = parent / "scripts" / "secrets" / "dfu_image_encrypt.py"
        if candidate.is_file():
            mod_name = "dfu_image_encrypt"
            existing = sys.modules.get(mod_name)
            if existing is not None:
                return existing
            spec = importlib.util.spec_from_file_location(mod_name, candidate)
            if spec is None or spec.loader is None:
                break
            mod = importlib.util.module_from_spec(spec)
            sys.modules[mod_name] = mod
            spec.loader.exec_module(mod)
            return mod
    sys.stderr.write("error: unable to locate scripts/secrets/dfu_image_encrypt.py\n")
    raise SystemExit(2)


def ihex_records(data: bytes, base: int) -> list[str]:
    """Emit Intel-HEX records (ELA + data) placing data at absolute base."""
    out: list[str] = []
    hi = (base >> 16) & 0xFFFF
    rec = bytes([2, 0, 0, 4, (hi >> 8) & 0xFF, hi & 0xFF])
    out.append(":" + rec.hex().upper() + f"{((-sum(rec)) & 0xFF):02X}")
    off = base & 0xFFFF
    for i in range(0, len(data), 16):
        chunk = data[i : i + 16]
        addr = off + i
        rec = bytes([len(chunk), (addr >> 8) & 0xFF, addr & 0xFF, 0]) + chunk
        out.append(":" + rec.hex().upper() + f"{((-sum(rec)) & 0xFF):02X}")
    return out


def _build_parser() -> argparse.ArgumentParser:
    """Build the command-line parser for the slot stager."""
    ap = argparse.ArgumentParser(description="Stage a dfu_bootloader slot image.")
    ap.add_argument(
        "--payload", required=True, help="raw app binary, linked at the SRAM run base 0x22020000"
    )
    ap.add_argument("--slot", required=True, choices=("a", "b"), help="target slot")
    ap.add_argument("--seq", type=int, default=1, help="monotonic sequence number")
    ap.add_argument(
        "--signed",
        action="store_true",
        help="payload is a rot_sign.py-signed [body][ra8_rot_trailer_t] "
        "image; the header img_len + CRC cover the body only and "
        "the trailer is staged contiguously for the RoT launch gate",
    )
    ap.add_argument(
        "--trailer-size",
        type=int,
        default=116,
        help="ra8_rot_trailer_t size in bytes (only with --signed)",
    )
    ap.add_argument(
        "--encrypt-pubkey",
        default="",
        help="optional device P-256 public key (PEM, 65-byte 0x04||X||Y, or 64-byte X||Y) "
        "to encrypt the slot body with ECIES-P256 + AES-128-CTR while preserving "
        "any plaintext-signed ROT1 trailer",
    )
    ap.add_argument(
        "--enc-seed",
        default="",
        help="optional hex seed (>= 16 bytes) for deterministic encryption tests "
        "(only valid with --encrypt-pubkey; defaults to OS CSPRNG)",
    )
    ap.add_argument("--out", required=True, help="output Intel HEX path")
    return ap


def _build_unsigned_slot(args: argparse.Namespace, raw: bytearray) -> tuple[int, int, bytes]:
    """Pad and optionally encrypt an unsigned slot payload."""
    if len(raw) % PAGE != 0:
        raw += b"\xff" * (PAGE - (len(raw) % PAGE))
    body_bytes = bytes(raw)
    if not args.encrypt_pubkey:
        return len(body_bytes), zlib.crc32(body_bytes) & 0xFFFFFFFF, body_bytes
    enc = _load_encrypt_module()
    pubkey65 = enc.load_device_pubkey(Path(args.encrypt_pubkey))
    seed = enc.parse_seed_hex(args.enc_seed) if args.enc_seed else None
    ciphertext, envelope = enc.encrypt_body(body_bytes, pubkey65, enc_seed=seed)
    return len(ciphertext), zlib.crc32(ciphertext) & 0xFFFFFFFF, ciphertext + envelope


def _build_signed_slot(args: argparse.Namespace, raw: bytes) -> tuple[int, int, bytes] | None:
    """Validate and optionally encrypt a ``rot_sign.py``-signed slot payload."""
    if len(raw) <= args.trailer_size:
        sys.stderr.write(f"error: signed image {len(raw)}B <= trailer {args.trailer_size}B\n")
        return None
    img_len = len(raw) - args.trailer_size
    if img_len % PAGE != 0:
        sys.stderr.write(
            f"error: signed body {img_len}B is not a multiple of {PAGE} "
            f"-- sign a page-aligned body\n"
        )
        return None
    if not args.encrypt_pubkey:
        return img_len, zlib.crc32(raw[:img_len]) & 0xFFFFFFFF, raw
    enc = _load_encrypt_module()
    pubkey65 = enc.load_device_pubkey(Path(args.encrypt_pubkey))
    seed = enc.parse_seed_hex(args.enc_seed) if args.enc_seed else None
    slot_bytes = enc.encrypt_signed_image(
        raw, pubkey65, enc_seed=seed, trailer_size=args.trailer_size
    )
    return img_len, zlib.crc32(slot_bytes[:img_len]) & 0xFFFFFFFF, slot_bytes


def _build_slot_body(args: argparse.Namespace) -> tuple[int, int, bytes] | None:
    """Return ``(img_len, crc, slot_bytes)``, or None after reporting a fault.

    The layouts differ in what the header covers. A plain payload is FF-padded
    to a page multiple and the CRC spans all of it. A signed slot is
    ``[body][ra8_rot_trailer_t]``: the header's img_len and CRC cover the BODY
    only, and the trailer is staged contiguously right after it so the RoT
    launch gate finds it at ``slot_base + img_len`` (see ra8_rot_trailer_after).
    When ``--encrypt-pubkey`` is provided, the body is encrypted with
    AES-128-CTR and followed by the 148-byte ``R8EN`` ECIES-P256 envelope
    (``[ciphertext][R8EN]`` or ``[ciphertext][R8EN][ROT1]``), with ``img_crc32``
    computed over the ciphertext body stored in MRAM.
    """
    if args.enc_seed and not args.encrypt_pubkey:
        sys.stderr.write("error: --enc-seed requires --encrypt-pubkey\n")
        return None

    raw = bytearray(Path(args.payload).read_bytes())
    if not args.signed:
        return _build_unsigned_slot(args, raw)
    return _build_signed_slot(args, bytes(raw))


def main(argv: list[str] | None = None) -> int:
    """Build the slot image from the command line and write the Intel HEX.

    Pads the payload to a PAGE multiple, computes the CRC over the staged body,
    and places the header in the slot's last page. Body and header land at
    absolute addresses derived from `--slot`, so the output HEX is
    slot-specific even though the payload is not.

    `--seq` selects which slot the bootloader prefers at boot: the higher
    sequence number wins. Staging an image with a sequence at or below the other
    slot's produces a valid image the bootloader will simply not choose --
    which looks exactly like a flash that did not take.

    Returns:
        0 on success, non-zero on a usage or validation failure.
    """
    args = _build_parser().parse_args(argv)

    base = SLOT_BASE[args.slot]
    built = _build_slot_body(args)
    if built is None:
        return 2
    img_len, crc, slot = built

    if len(slot) > HDR_OFFSET:
        sys.stderr.write(f"error: slot content {len(slot)} bytes exceeds capacity {HDR_OFFSET}\n")
        return 2

    # entry == RUN_BASE (copy-to-run): the bootloader copies img_len body bytes
    # there and launches it; the same image is valid in either slot.
    hdr = struct.pack("<5I", HDR_MAGIC, args.seq, img_len, crc, RUN_BASE) + b"\x00" * 12

    records = ihex_records(slot, base)
    records += ihex_records(hdr, base + HDR_OFFSET)
    records.append(":00000001FF")
    with Path(args.out).open("w", encoding="ascii") as f:
        f.write("\n".join(records) + "\n")

    if args.signed and args.encrypt_pubkey:
        kind = "signed+encrypted"
    elif args.encrypt_pubkey:
        kind = "encrypted"
    elif args.signed:
        kind = "signed"
    else:
        kind = "plain"
    print(
        f"slot {args.slot.upper()} @0x{base:08X} ({kind}): img_len={img_len}B "
        f"slot={len(slot)}B crc=0x{crc:08X} hdr@0x{base + HDR_OFFSET:08X} "
        f"seq={args.seq} -> {args.out}"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
