# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Unit tests for scripts/hil/verify_manifest_adapter.py (RFC 0002 Phase 2 star-hil)."""

from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import verify_manifest_adapter as adapter

_EXPECTED_ETH_PORT = 9000


def _expect(cond: bool, msg: str) -> None:
    if not cond:
        raise AssertionError(msg)


def _expect_eq(actual: object, expected: object) -> None:
    if actual != expected:
        msg = f"expected {expected!r}, got {actual!r}"
        raise AssertionError(msg)


class VerifyManifestAdapterTests(unittest.TestCase):
    """Tests for verify.zon manifest.json detection and board adaptation."""

    def test_detects_verify_vs_legacy_manifest(self) -> None:
        """Distinguish ra8_verify manifest.json from board-scoped hil-manifest.json."""
        verify_doc = {
            "schema_version": 1,
            "cases": [{"id": "a/b", "shared": {"mode": "uart_scrape"}}],
        }
        legacy_doc = {"schema_version": 1, "board": "ek-ra8d2", "cases": [{"id": "a/b"}]}
        _expect(adapter.is_verify_manifest(verify_doc), "expected verify manifest")
        _expect(not adapter.is_verify_manifest(legacy_doc), "expected legacy manifest")

    def test_adapts_board_cases_and_excludes(self) -> None:
        """Filter by board/exclusions and map eth_tcp -> hil_eth_tcp + recovery_elf."""
        verify_doc = {
            "schema_version": 1,
            "cases": [
                {
                    "id": "examples/ek_ra8d2/blink",
                    "app": "blink",
                    "board": "ek-ra8d2",
                    "elf_rel": "zig-out/arm/blink.elf",
                    "excluded": None,
                    "shared": {
                        "lanes": ["ek-ra8d2"],
                        "mode": "jlink_memprobe",
                        "memprobe": {
                            "symbol": "g_blink_tick",
                            "min_advance": 5,
                            "probe_seconds": 3,
                        },
                    },
                },
                {
                    "id": "examples/ek_ra8d2/hw_validated/hil/skipped_case",
                    "app": "skipped_case",
                    "board": "ek-ra8d2",
                    "elf_rel": "zig-out/arm/skipped_case.elf",
                    "excluded": {"reason": "bench waiver"},
                    "shared": {"lanes": ["ek-ra8d2"], "mode": "uart_scrape", "expect": "OK"},
                },
                {
                    "id": "examples/ek_ra8d2/hw_validated/hil/eth_ping",
                    "app": "eth_ping",
                    "board": "ek-ra8d2",
                    "elf_rel": "zig-out/arm/eth_ping.elf",
                    "excluded": None,
                    "shared": {
                        "lanes": ["ek-ra8d2"],
                        "mode": "eth_tcp",
                        "expect": "PING OK",
                        "hil_timeout_s": 25,
                        "eth_tcp": {"port": _EXPECTED_ETH_PORT, "proto": "tcp"},
                    },
                },
                {
                    "id": "examples/fpb_ra8e1/blink_ra8e1",
                    "app": "blink_ra8e1",
                    "board": "fpb-ra8e1",
                    "elf_rel": "zig-out/arm/blink_ra8e1.elf",
                    "excluded": None,
                    "shared": {
                        "lanes": ["fpb-ra8e1"],
                        "mode": "jlink_memprobe",
                        "memprobe": {"symbol": "g_tick", "min_advance": 2, "probe_seconds": 2},
                    },
                },
            ],
        }
        ci_cfg = {
            "hil": {
                "ek-ra8d2": {
                    "uart_device": "/dev/ttyACM0",
                    "uart_baud": 115200,
                    "lease_duration": "90m",
                }
            }
        }
        out = adapter.adapt_verify_manifest(verify_doc, board="ek-ra8d2", ci_config=ci_cfg)
        _expect_eq(out["board"], "ek-ra8d2")
        _expect_eq(out["lease_duration"], "90m")
        _expect_eq(out["source_format"], "verify_manifest")
        _expect_eq([c["app_name"] for c in out["cases"]], ["blink", "eth_ping"])
        _expect_eq(out["cases"][0]["symbol"], "g_blink_tick")
        _expect_eq(out["cases"][1]["mode"], "hil_eth_tcp")
        _expect_eq(out["cases"][1]["port"], _EXPECTED_ETH_PORT)
        _expect(
            str(out["recovery_elf"]).startswith("examples_ek_ra8d2_blink__"),
            "unexpected recovery_elf",
        )

    def test_propagates_expect_short_ok(self) -> None:
        verify_doc = {
            "schema_version": 1,
            "cases": [
                {
                    "id": "examples/ek_ra8d2/spi_loopback",
                    "board": "ek-ra8d2",
                    "app": "spi_loopback",
                    "elf_rel": "zig-out/arm/spi_loopback.elf",
                    "excluded": None,
                    "shared": {
                        "lanes": ["ek-ra8d2"],
                        "mode": "uart_scrape",
                        "expect": "spi: pass",
                        "expect_short_ok": True,
                        "hil_timeout_s": 10,
                    },
                }
            ],
        }
        out = adapter.adapt_verify_manifest(verify_doc, board="ek-ra8d2")
        _expect_eq(out["cases"][0].get("expect_short_ok"), True)


if __name__ == "__main__":
    unittest.main()
