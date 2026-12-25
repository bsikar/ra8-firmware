#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Adversarial CLI and parser tests for ``scripts/hil/hil_lane_guard.py``."""

from __future__ import annotations

import io
import json
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import hil_lane_guard as guard

REPO_ROOT = Path(__file__).resolve().parents[2]
LANES_CONFIG = REPO_ROOT / "ci" / "hil-lanes.json"


def _expect(condition: bool, message: str) -> None:
    if not condition:
        raise AssertionError(message)


def _expect_eq(actual: object, expected: object) -> None:
    if actual != expected:
        msg = f"expected {expected!r}, got {actual!r}"
        raise AssertionError(msg)


class TestHilLaneGuardCliHardening(unittest.TestCase):
    """Exercise malformed CLI inputs, strict dict parsing, and YAML comments."""

    def setUp(self) -> None:
        """Load the repository's canonical hil-lanes.json config."""
        self.lanes_cfg = guard.load_lanes_config(LANES_CONFIG)
        self.ek_cfg = guard.get_board_cfg(self.lanes_cfg, "ek-ra8d2")

    def test_extract_sw4_rejects_bad_types_and_conflicting_keys(self) -> None:
        """Non-string profile/switch values and conflicting duplicate keys fail closed."""
        _expect_eq(guard.parse_sw4_spec('{"profile": 123}', self.ek_cfg), (None, None))
        _expect_eq(guard.parse_sw4_spec('{"profile": true}', self.ek_cfg), (None, None))
        _expect_eq(
            guard.parse_sw4_spec('{"switches": {"1": true}}', self.ek_cfg),
            (None, None),
        )
        _expect_eq(
            guard.parse_sw4_spec('{"switches": {"1": "ON", "SW4-1": "OFF"}}', self.ek_cfg),
            (None, None),
        )
        prof, switches = guard.parse_sw4_spec(
            '{"switches": {"sw4_1": "off", "SW4-2": "off", "RA8_SW4_3": "off", "4": "off"}}',
            self.ek_cfg,
        )
        _expect(switches is not None and switches.get("1") == "OFF", "case-insensitive prefix")
        _expect(prof is None or isinstance(prof, str), "profile is str or None")

    def test_deployment_sw4_handles_inline_comment_and_crlf(self) -> None:
        """Deployment YAML parser strips inline comments and CRLF endings cleanly."""
        with tempfile.TemporaryDirectory() as tmp:
            dep = Path(tmp) / "deployment.yml"
            dep.write_bytes(b"boards:\r\n  ek-ra8d2:\r\n    sw4_profile: default # factory DIP\r\n")
            opts = guard.Sw4VerifyOptions(deployment_file=dep, env={})
            res = guard.verify_sw4(self.lanes_cfg, "ek-ra8d2", "default", options=opts)
            _expect_eq(res["verdict"], "PASS")
            _expect_eq(res["verification_source"], "deployment_config")

    def test_unclosed_probe_cmd_fails_closed_without_traceback(self) -> None:
        """Malformed shlex syntax in --sw4-probe-cmd yields CONFIG_ERROR cleanly."""
        opts = guard.Sw4VerifyOptions(sw4_probe_cmd='echo "unterminated', env={})
        res = guard.verify_sw4(self.lanes_cfg, "ek-ra8d2", "default", options=opts)
        _expect_eq(res["verdict"], "CONFIG_ERROR")
        _expect_eq(res["exit_code"], guard.EXIT_CONFIG_ERROR)
        _expect("invalid SW4 probe command syntax" in str(res["reason"]), "missing syntax error")

    def test_cli_write_summary_and_resolve_lane_reject_malformed_inputs(self) -> None:
        """Bad JSON flags, malformed TSV rows, and bad manifests return EXIT_USAGE_ERROR."""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            out = root / "summary.json"
            bad_cases = root / "bad_cases.tsv"
            bad_cases.write_text("only_one_column\n", encoding="utf-8")
            bad_manifest = root / "bad_manifest.json"
            bad_manifest.write_text("[1, 2, 3]\n", encoding="utf-8")

            cases_argv = [
                [
                    "write-summary",
                    "--output",
                    str(out),
                    "--verdict",
                    "PASS",
                    "--exit-code",
                    "0",
                    "--board",
                    "ek-ra8d2",
                    "--lane",
                    "default",
                    "--sw4-json",
                    "{not-json",
                ],
                [
                    "write-summary",
                    "--output",
                    str(out),
                    "--verdict",
                    "PASS",
                    "--exit-code",
                    "0",
                    "--board",
                    "ek-ra8d2",
                    "--lane",
                    "default",
                    "--coprocessor-json",
                    "[1,2]",
                ],
                [
                    "write-summary",
                    "--output",
                    str(out),
                    "--verdict",
                    "PASS",
                    "--exit-code",
                    "0",
                    "--board",
                    "ek-ra8d2",
                    "--lane",
                    "default",
                    "--cases-file",
                    str(bad_cases),
                ],
                [
                    "resolve-lane",
                    "--board",
                    "ek-ra8d2",
                    "--manifest",
                    str(bad_manifest),
                ],
                [
                    "resolve-lane",
                    "--board",
                    "ek-ra8d2",
                    "--manifest",
                    str(root / "missing.json"),
                ],
            ]
            for argv in cases_argv:
                with redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
                    rc = guard.main(argv)
                _expect_eq(rc, guard.EXIT_USAGE_ERROR)

            # Valid TSV with CRLF writes cleanly.
            ok_cases = root / "ok_cases.tsv"
            ok_cases.write_bytes(b"case_a\tPASS\r\ncase_b\tFAIL\ttimeout\r\n")
            with redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
                rc = guard.main(
                    [
                        "write-summary",
                        "--output",
                        str(out),
                        "--verdict",
                        "FAIL",
                        "--exit-code",
                        "1",
                        "--board",
                        "ek-ra8d2",
                        "--lane",
                        "default",
                        "--cases-file",
                        str(ok_cases),
                    ]
                )
            _expect_eq(rc, guard.EXIT_PASS)
            summary = json.loads(out.read_text(encoding="utf-8"))
            _expect_eq(summary["counts"]["passed"], 1)
            _expect_eq(summary["counts"]["failed"], 1)


if __name__ == "__main__":
    unittest.main()
