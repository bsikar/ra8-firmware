#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Adversarial unit tests for scripts/secrets/rot_keystore.py."""

from __future__ import annotations

import json
import os
import stat
import sys
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO_ROOT / "scripts" / "secrets"))

import rot_keystore  # noqa: E402

SAMPLE_PEM_V1 = "-----BEGIN PRIVATE KEY-----\nFAKEKEYDATA_V1\n-----END PRIVATE KEY-----\n"
SAMPLE_PEM_V2 = "-----BEGIN PRIVATE KEY-----\nFAKEKEYDATA_V2\n-----END PRIVATE KEY-----\n"
EXPECTED_V2 = 2
MODE_DIR_PRIVATE = 0o700
MODE_FILE_PRIVATE = 0o600


def _expect(condition: bool, message: str) -> None:
    if not condition:
        raise AssertionError(message)


def _sample_tags(fp: str, note: str) -> dict[str, str]:
    return {
        "fingerprint": fp,
        "algorithm": "ecdsa-p256",
        "created_at": "2026-01-01T00:00:00+00:00",
        "git_commit": "abc1234",
        "note": note,
    }


class RotKeystoreAdversarialTests(unittest.TestCase):
    """Verify atomic 0600 secret writes, symlink/traversal refusal, and lifecycle."""

    def test_store_get_idempotency_and_strict_permissions(self) -> None:
        """Stored keys and history.json are created 0600 atomically with no temp leaks."""
        with tempfile.TemporaryDirectory() as tmp:
            store_dir = Path(tmp) / "keystore"
            prev = os.environ.get("RA8_ROT_STORE_DIR")
            os.environ["RA8_ROT_STORE_DIR"] = str(store_dir)
            try:
                backend = rot_keystore.LocalBackend()
                v1 = backend.store(SAMPLE_PEM_V1, _sample_tags("a" * 64, "initial"))
                _expect(v1 == 1, f"expected v1=1, got {v1}")
                # Idempotent duplicate store of latest fingerprint keeps version 1.
                v1_dup = backend.store(SAMPLE_PEM_V1, _sample_tags("a" * 64, "dup"))
                _expect(v1_dup == 1, f"expected idempotent v1=1, got {v1_dup}")

                v2 = backend.store(SAMPLE_PEM_V2, _sample_tags("b" * 64, "rekey"))
                _expect(v2 == EXPECTED_V2, f"expected v2=2, got {v2}")
                _expect(backend.get(1) == SAMPLE_PEM_V1, "v1 payload mismatch")
                _expect(backend.get(None) == SAMPLE_PEM_V2, "latest payload mismatch")

                # Verify strict permissions and zero leftover temp files.
                dir_mode = stat.S_IMODE(store_dir.stat().st_mode)
                _expect(dir_mode == MODE_DIR_PRIVATE, f"store dir mode {oct(dir_mode)} != 0o700")
                for entry in store_dir.iterdir():
                    _expect(".tmp." not in entry.name, f"temp file leaked: {entry.name}")
                    fmode = stat.S_IMODE(entry.stat().st_mode)
                    _expect(fmode == MODE_FILE_PRIVATE, f"{entry.name} mode {oct(fmode)} != 0o600")
            finally:
                if prev is None:
                    os.environ.pop("RA8_ROT_STORE_DIR", None)
                else:
                    os.environ["RA8_ROT_STORE_DIR"] = prev

    def test_rejects_traversal_and_symlink_escape_in_history(self) -> None:
        """Crafted history.json file entries cannot traverse or follow symlinks outside store."""
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            outside = base / "outside.pem"
            outside.write_text("TOP_SECRET_OUTSIDE\n", encoding="ascii")
            store_dir = base / "keystore"
            prev = os.environ.get("RA8_ROT_STORE_DIR")
            os.environ["RA8_ROT_STORE_DIR"] = str(store_dir)
            try:
                backend = rot_keystore.LocalBackend()
                # 1. Path traversal in history.json
                traversal_entries = [
                    {"version": 1, "file": "../outside.pem", **_sample_tags("c" * 64, "bad")}
                ]
                (store_dir / "history.json").write_text(
                    json.dumps(traversal_entries), encoding="utf-8"
                )
                raised = False
                try:
                    backend.get(1)
                except rot_keystore.KeyStoreError:
                    raised = True
                _expect(raised, "path traversal in history.json was accepted")

                # 2. Symlink entry inside store pointing outside
                sym_key = store_dir / "rot-v002-symlink.pem"
                sym_key.symlink_to(outside)
                sym_entries = [
                    {"version": 2, "file": sym_key.name, **_sample_tags("d" * 64, "sym")}
                ]
                (store_dir / "history.json").write_text(json.dumps(sym_entries), encoding="utf-8")
                raised_sym = False
                try:
                    backend.get(2)
                except rot_keystore.KeyStoreError:
                    raised_sym = True
                _expect(raised_sym, "symlinked key entry in store was accepted")

                # 3. Refusing symlink overwrite on _write_secret_atomic
                target_sym = base / "out_sym.pem"
                target_sym.symlink_to(outside)
                raised_write = False
                try:
                    rot_keystore._write_secret_atomic(target_sym, SAMPLE_PEM_V1)  # noqa: SLF001
                except rot_keystore.KeyStoreError:
                    raised_write = True
                _expect(raised_write, "atomic secret write overwrote symlink target")
            finally:
                if prev is None:
                    os.environ.pop("RA8_ROT_STORE_DIR", None)
                else:
                    os.environ["RA8_ROT_STORE_DIR"] = prev


if __name__ == "__main__":
    unittest.main()
