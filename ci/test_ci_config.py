#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Unit tests for ci/ci-config.json and ci/validate_ci_config.py."""

from __future__ import annotations

import json
import re
import sys
import tempfile
import unittest
from collections.abc import Callable
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent))
import validate_ci_config as vcc

REPO_ROOT = Path(__file__).resolve().parent.parent
CONFIG_PATH = REPO_ROOT / "ci" / "ci-config.json"


def _expect(cond: object, msg: str) -> None:
    if not cond:
        raise AssertionError(msg)


def _expect_eq(actual: object, expected: object) -> None:
    if actual != expected:
        msg = f"expected {expected!r}, got {actual!r}"
        raise AssertionError(msg)


def _expect_config_error(pattern: str, fn: Callable[[], object]) -> None:
    try:
        fn()
    except vcc.ConfigError as exc:
        if not re.search(pattern, str(exc)):
            msg = f"ConfigError {str(exc)!r} did not match {pattern!r}"
            raise AssertionError(msg) from exc
        return
    msg = f"expected ConfigError matching {pattern!r}"
    raise AssertionError(msg)


def _hil_spec_to_verify_zon(spec: str) -> str:
    """Build a canonical verify.zon string from a compact KEY=VALUE test fixture."""
    vals: dict[str, str] = {}
    for raw in spec.splitlines():
        s = raw.strip()
        if not s or s.startswith("#") or "=" not in s:
            continue
        k, v = s.split("=", 1)
        vals[k.strip()] = v.strip().strip('"').strip("'")
    mode = vals.get("HIL_MODE", "uart_scrape")
    if mode == "hil_eth_tcp":
        mode = "eth_tcp"
    parts = [f'.lanes = .{{"ek-ra8d2"}}', f".mode = .{mode}"]
    if "HIL_EXPECT" in vals:
        parts.append(f'.expect = "{vals["HIL_EXPECT"]}"')
    if "HIL_EXPECT_NEGATIVE" in vals:
        negs = ", ".join(f'"{x}"' for x in vals["HIL_EXPECT_NEGATIVE"].split("|") if x)
        parts.append(f".expect_negative = .{{ {negs} }}")
    if "HIL_TIMEOUT_S" in vals:
        parts.append(f'.hil_timeout_s = {vals["HIL_TIMEOUT_S"]}')
    if vals.get("HIL_POST_POWER_CYCLE_HALT") in ("1", "true"):
        parts.append(".post_power_cycle_halt = true")
    if vals.get("HIL_PROVISION_WIFI") in ("1", "true"):
        parts.append(".provision_wifi = true")
    if vals.get("HIL_SELF_BUILD") in ("1", "true"):
        parts.append(".self_build = true")
    if mode == "jlink_memprobe":
        mp = []
        if "HIL_PROBE_SYMBOL" in vals:
            mp.append(f'.symbol = "{vals["HIL_PROBE_SYMBOL"]}"')
        if "HIL_PROBE_MIN_ADVANCE" in vals:
            mp.append(f'.min_advance = {vals["HIL_PROBE_MIN_ADVANCE"]}')
        if "HIL_PROBE_SECONDS" in vals:
            mp.append(f'.probe_seconds = {vals["HIL_PROBE_SECONDS"]}')
        if "HIL_PROBE_BOOT_S" in vals:
            mp.append(f'.boot_s = {vals["HIL_PROBE_BOOT_S"]}')
        if "HIL_PROBE_FAILURE_SYMBOL" in vals:
            mp.append(f'.failure_symbol = "{vals["HIL_PROBE_FAILURE_SYMBOL"]}"')
        if "HIL_PROBE_MAX_FAILURE" in vals:
            mp.append(f'.max_failure = {vals["HIL_PROBE_MAX_FAILURE"]}')
        parts.append(".memprobe = .{ " + ", ".join(mp) + " }")
    elif mode == "rtt_scrape":
        rtt = []
        if "HIL_RTT_BUF_SYMBOL" in vals:
            rtt.append(f'.buf_symbol = "{vals["HIL_RTT_BUF_SYMBOL"]}"')
        if "HIL_RTT_BUF_BYTES" in vals:
            rtt.append(f'.buf_bytes = {vals["HIL_RTT_BUF_BYTES"]}')
        parts.append(".rtt = .{ " + ", ".join(rtt) + " }")
    elif mode == "eth_tcp":
        eth = []
        if "HIL_BOARD_IP" in vals:
            eth.append(f'.board_ip = "{vals["HIL_BOARD_IP"]}"')
        if "HIL_PORT" in vals:
            eth.append(f'.port = {vals["HIL_PORT"]}')
        if "HIL_PROTO" in vals:
            eth.append(f'.proto = .{vals["HIL_PROTO"]}')
        if "HIL_PAYLOAD_BYTES" in vals:
            eth.append(f'.payload_bytes = {vals["HIL_PAYLOAD_BYTES"]}')
        if "HIL_BOOT_TIMEOUT_S" in vals:
            eth.append(f'.boot_timeout_s = {vals["HIL_BOOT_TIMEOUT_S"]}')
        if "HIL_PROBE_TIMEOUT_S" in vals:
            eth.append(f'.probe_timeout_s = {vals["HIL_PROBE_TIMEOUT_S"]}')
        parts.append(".eth_tcp = .{ " + ", ".join(eth) + " }")
    elif mode == "c6_camera_livestream":
        cam = []
        if "HIL_FRAME_WIDTH" in vals:
            cam.append(f'.frame_width = {vals["HIL_FRAME_WIDTH"]}')
        if "HIL_FRAME_HEIGHT" in vals:
            cam.append(f'.frame_height = {vals["HIL_FRAME_HEIGHT"]}')
        parts.append(".camera_livestream = .{ " + ", ".join(cam) + " }")
    return ".{ .schema_version = 1, .shared = .{ " + ", ".join(parts) + " } }\n"


def _write_app(root: Path, rel: str, hil_conf: str) -> None:
    app_dir = root / rel
    app_dir.mkdir(parents=True, exist_ok=True)
    (app_dir / "verify.zon").write_text(_hil_spec_to_verify_zon(hil_conf), encoding="utf-8")


def _base_config() -> dict[str, object]:
    return {
        "schema_version": 1,
        "hil": {
            "ek-ra8d2": {
                "uart_device": "/dev/serial/by-id/usb-SEGGER_J-Link_000000000001-if00",
                "uart_baud": 115200,
                "lease_duration": "30m",
                "selectors": {
                    "roots": ["examples/a"],
                    "modes": ["jlink_memprobe", "uart_scrape"],
                    "exclude": {},
                },
                "cases": [],
            },
            "fpb-ra8e1": {
                "uart_device": None,
                "uart_baud": 115200,
                "lease_duration": "15m",
                "selectors": {
                    "roots": ["examples/fpb_ra8e1"],
                    "modes": ["jlink_memprobe"],
                    "exclude": {},
                },
                "cases": [],
            },
            "fpb-ra4t1": {
                "uart_device": None,
                "uart_baud": 115200,
                "lease_duration": "15m",
                "selectors": {
                    "roots": ["examples/fpb_ra4t1"],
                    "modes": ["jlink_memprobe"],
                    "exclude": {},
                },
                "cases": [],
            },
        },
    }


class RealRepoConfigTests(unittest.TestCase):
    """Validate the committed repository ci/ci-config.json."""

    def test_real_config_validates_all_boards(self) -> None:
        """All three boards resolve cleanly with silicon-verified ek-ra8d2 cases."""
        resolved = vcc.validate_ci_config(CONFIG_PATH, REPO_ROOT)
        _expect_eq(resolved["schema_version"], 1)
        _expect(
            bool(re.match(r"^[0-9a-f]{40}$", str(resolved["eil_harness_commit"]))),
            "tools/eil_harness/build.zig.zon must pin a 40-hex SHA",
        )

        hil = resolved["hil"]
        _expect(isinstance(hil, dict), "hil must be dict")
        ek_cases = hil["ek-ra8d2"]["cases"]
        min_multi_app_cases = 100
        _expect(
            len(ek_cases) >= min_multi_app_cases,
            f"expected >= {min_multi_app_cases} ek-ra8d2 HIL cases, got {len(ek_cases)}",
        )
        modes = {c["mode"] for c in ek_cases}
        _expect_eq(modes, {"jlink_memprobe", "uart_scrape", "rtt_scrape", "hil_eth_tcp"})

        ek_ids = {c["id"] for c in ek_cases}
        for included_name in (
            "blink",
            "uart_hello",
            "camera_capture",
            "eth_open_probe",
            "usb_selftest_cdc",
            "ulpt_demo",
            "lpm_deep_sleep_demo",
            "ra8_box_pair_zig",
            "rtt_log_demo",
            "rtos_tcpip_tcp_echo",
            "mem_subsystem",
            "pdg_delay_demo",
            "psa_crypto_hil",
            "rsip_sha256_kat",
            "ra8_cache_store_demo",
            "ra8_io_cache_demo",
            "ra8_io_demo",
            "ra8_io_fsfmt_demo",
            "ra8_io_sdram_demo",
            "rng_demo",
            "rot_verify_hil",
            "rtc_alarm",
            "rtc_periodic_demo",
            "cache_hal_enable_demo",
            "hal_timebase_demo",
            "scb_diag_demo",
            "mpu_boot_map_hal",
            "eth_gptp_timestamp_demo",
            "secure_app_vault_kat",
        ):
            _expect(
                f"examples/ek_ra8d2/{included_name}" in ek_ids,
                f"missing expected silicon-verified app {included_name}",
            )
        _expect_eq(len(ek_cases), 193)

        blink = next(c for c in ek_cases if c["id"].endswith("/blink"))
        _expect_eq(blink["mode"], "jlink_memprobe")
        _expect_eq(
            [c["id"] for c in hil["fpb-ra8e1"]["cases"]],
            [
                "examples/fpb_ra8e1/blink_fpb_ra8e1",
                "examples/fpb_ra8e1/clock_pwr_fpb_ra8e1",
            ],
        )
        fpb_ra4t1_ids = [c["id"] for c in hil["fpb-ra4t1"]["cases"]]
        _expect_eq(len(fpb_ra4t1_ids), 17)
        _expect(
            "examples/fpb_ra4t1/blink_fpb_ra4t1" in fpb_ra4t1_ids,
            "missing blink_fpb_ra4t1 in fpb-ra4t1 HIL cases",
        )
        _expect(
            "examples/fpb_ra4t1/clock_pwr_fpb_ra4t1" in fpb_ra4t1_ids,
            "missing clock_pwr_fpb_ra4t1 in fpb-ra4t1 HIL cases",
        )

class SyntheticValidationTests(unittest.TestCase):
    """Test name-clobbering protection and fail-closed config validation."""

    def setUp(self) -> None:
        """Create a temporary synthetic repository with colliding basename apps."""
        self._tmp = tempfile.TemporaryDirectory()
        self.root = Path(self._tmp.name)
        _write_app(
            self.root,
            "examples/a/blink",
            'HIL_MODE=jlink_memprobe\nHIL_PROBE_SYMBOL="g_blink_tick"\n'
            "HIL_PROBE_MIN_ADVANCE=5\nHIL_PROBE_SECONDS=3\n",
        )
        _write_app(
            self.root,
            "examples/b/blink",
            'HIL_MODE=uart_scrape\nHIL_EXPECT="hello, world!"\nHIL_TIMEOUT_S=10\n',
        )
        _write_app(
            self.root,
            "examples/fpb_ra8e1/blink_fpb_ra8e1",
            'HIL_MODE=jlink_memprobe\nHIL_PROBE_SYMBOL="g_blink_fpb_ra8e1_tick"\n'
            "HIL_PROBE_MIN_ADVANCE=5\nHIL_PROBE_SECONDS=3\n",
        )
        _write_app(
            self.root,
            "examples/fpb_ra4t1/blink_fpb_ra4t1",
            'HIL_MODE=jlink_memprobe\nHIL_PROBE_SYMBOL="g_blink_fpb_ra4t1_tick"\n'
            "HIL_PROBE_MIN_ADVANCE=5\nHIL_PROBE_SECONDS=3\n",
        )

    def tearDown(self) -> None:
        """Clean up temporary repository directory."""
        self._tmp.cleanup()

    def _write_cfg(self, cfg: dict[str, object]) -> Path:
        p = self.root / "ci-config.json"
        p.write_text(json.dumps(cfg), encoding="utf-8")
        return p

    def test_colliding_basenames_get_distinct_canonical_ids_and_artifact_keys(self) -> None:
        """Same-basename apps in different dirs produce distinct IDs and artifact keys."""
        cfg = _base_config()
        ek = cfg["hil"]["ek-ra8d2"]  # type: ignore[index]
        ek["selectors"]["roots"] = ["examples/a", "examples/b"]
        resolved = vcc.validate_ci_config(self._write_cfg(cfg), self.root)
        cases = resolved["hil"]["ek-ra8d2"]["cases"]  # type: ignore[index]
        _expect_eq([c["id"] for c in cases], ["examples/a/blink", "examples/b/blink"])
        keys = [c["artifact_key"] for c in cases]
        _expect_eq(len(set(keys)), 2)
        _expect(keys[0].startswith("examples--a--blink-"), "unexpected key prefix 0")
        _expect(keys[1].startswith("examples--b--blink-"), "unexpected key prefix 1")

    def test_rejects_flat_basename_case_id(self) -> None:
        """Flat basename IDs are rejected."""
        cfg = _base_config()
        cfg["hil"]["ek-ra8d2"]["cases"] = [{"id": "blink"}]  # type: ignore[index]
        cfg_path = self._write_cfg(cfg)
        _expect_config_error(
            "not a flat basename",
            lambda: vcc.validate_ci_config(cfg_path, self.root),
        )

    def test_rejects_duplicate_canonical_id_in_cases(self) -> None:
        """Duplicate canonical IDs in explicit cases are rejected."""
        cfg = _base_config()
        cfg["hil"]["ek-ra8d2"]["cases"] = [  # type: ignore[index]
            {"id": "examples/b/blink"},
            {"id": "examples/b/blink"},
        ]
        cfg_path = self._write_cfg(cfg)
        _expect_config_error(
            "duplicate canonical case id",
            lambda: vcc.validate_ci_config(cfg_path, self.root),
        )

    def test_rejects_unflagged_overlap_between_selectors_and_cases(self) -> None:
        """Overlapping selector and case entries without override=true fail."""
        cfg = _base_config()
        cfg["hil"]["ek-ra8d2"]["cases"] = [{"id": "examples/a/blink"}]  # type: ignore[index]
        cfg_path = self._write_cfg(cfg)
        _expect_config_error(
            "duplicate canonical case id",
            lambda: vcc.validate_ci_config(cfg_path, self.root),
        )

    def test_allows_explicit_override_and_disable_with_reason(self) -> None:
        """Explicit override=true merges fields and enabled=false drops with reason."""
        cfg = _base_config()
        ek = cfg["hil"]["ek-ra8d2"]  # type: ignore[index]
        ek["selectors"]["roots"] = ["examples/a", "examples/b"]
        ek["cases"] = [
            {"id": "examples/a/blink", "override": True, "seconds": 7},
            {
                "id": "examples/b/blink",
                "override": True,
                "enabled": False,
                "reason": "skip in test",
            },
        ]
        resolved = vcc.validate_ci_config(self._write_cfg(cfg), self.root)
        cases = resolved["hil"]["ek-ra8d2"]["cases"]  # type: ignore[index]
        _expect_eq(len(cases), 1)
        _expect_eq(cases[0]["id"], "examples/a/blink")
        _expect_eq(cases[0]["seconds"], 7)

    def test_rejects_duplicate_artifact_keys(self) -> None:
        """Duplicate artifact keys across cases are rejected."""
        cfg = _base_config()
        ek = cfg["hil"]["ek-ra8d2"]  # type: ignore[index]
        ek["selectors"]["roots"] = ["examples/a", "examples/b"]
        cfg_path = self._write_cfg(cfg)
        with patch.object(vcc, "artifact_key_for_case", return_value="colliding-key"):
            _expect_config_error(
                "duplicate artifact_key",
                lambda: vcc.validate_ci_config(cfg_path, self.root),
            )

    def test_rejects_missing_app_or_hil_conf(self) -> None:
        """Missing app directories or missing hil.conf files fail validation."""
        cfg = _base_config()
        cfg["hil"]["ek-ra8d2"]["cases"] = [{"id": "examples/a/nonexistent"}]  # type: ignore[index]
        cfg_path1 = self._write_cfg(cfg)
        _expect_config_error("does not exist", lambda: vcc.validate_ci_config(cfg_path1, self.root))

        (self.root / "examples/a/no_conf").mkdir(parents=True)
        cfg["hil"]["ek-ra8d2"]["cases"] = [{"id": "examples/a/no_conf"}]  # type: ignore[index]
        cfg_path2 = self._write_cfg(cfg)
        _expect_config_error(
            "missing verify.zon", lambda: vcc.validate_ci_config(cfg_path2, self.root)
        )

    def test_rejects_empty_exclude_reason(self) -> None:
        """Empty exclusion reasons fail validation."""
        cfg = _base_config()
        ek = cfg["hil"]["ek-ra8d2"]  # type: ignore[index]
        ek["selectors"]["exclude"] = {"examples/a/blink": "   "}
        cfg_path = self._write_cfg(cfg)
        _expect_config_error(
            "reason must be non-empty",
            lambda: vcc.validate_ci_config(cfg_path, self.root),
        )


class ExtendedHilModeConfigTests(unittest.TestCase):
    """Verify validation and resolution for rtt_scrape, hil_eth_tcp, and POR recovery."""

    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.root = Path(self._tmp.name)
        _write_app(
            self.root,
            "examples/ek_ra8d2/blink",
            "HIL_MODE=jlink_memprobe\nHIL_PROBE_SYMBOL=g_blink_tick\n",
        )
        _write_app(
            self.root,
            "examples/ek_ra8d2/hw_validated/hil/rtt_demo",
            (
                "HIL_MODE=rtt_scrape\n"
                "HIL_EXPECT=\"rtt_demo: ok\"\n"
                "HIL_EXPECT_NEGATIVE=\"HardFault|FAIL\"\n"
                "HIL_RTT_BUF_SYMBOL=s_rtt_up_buf\n"
                "HIL_RTT_BUF_BYTES=128\n"
                "HIL_TIMEOUT_S=8\n"
            ),
        )
        _write_app(
            self.root,
            "examples/ek_ra8d2/hw_validated/hil/eth_echo",
            (
                "HIL_MODE=hil_eth_tcp\n"
                "HIL_BOARD_IP=\"192.168.1.42\"\n"
                "HIL_PORT=7\n"
                "HIL_PROTO=tcp\n"
                "HIL_PAYLOAD_BYTES=256\n"
                "HIL_BOOT_TIMEOUT_S=25\n"
                "HIL_PROBE_TIMEOUT_S=15\n"
            ),
        )
        _write_app(
            self.root,
            "examples/ek_ra8d2/hw_validated/hil/lpm_demo",
            (
                "HIL_MODE=uart_scrape\n"
                "HIL_EXPECT=\"lpm_deep: boot\"\n"
                "HIL_POST_POWER_CYCLE_HALT=1\n"
            ),
        )
        _write_app(
            self.root,
            "examples/fpb_ra8e1/blink",
            "HIL_MODE=jlink_memprobe\nHIL_PROBE_SYMBOL=g_blink_tick\n",
        )
        _write_app(
            self.root,
            "examples/fpb_ra4t1/blink",
            "HIL_MODE=jlink_memprobe\nHIL_PROBE_SYMBOL=g_blink_tick\n",
        )

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def _write_cfg(self, cfg: dict[str, object]) -> Path:
        p = self.root / "ci-config.json"
        p.write_text(json.dumps(cfg), encoding="utf-8")
        return p

    def test_resolves_rtt_eth_and_recovery_elf(self) -> None:
        cfg = _base_config()
        ek = cfg["hil"]["ek-ra8d2"]  # type: ignore[index]
        ek["selectors"] = {
            "roots": ["examples/ek_ra8d2"],
            "modes": ["jlink_memprobe", "uart_scrape", "rtt_scrape", "hil_eth_tcp"],
            "exclude": {},
        }
        resolved = vcc.validate_ci_config(self._write_cfg(cfg), self.root)
        ek_res = resolved["hil"]["ek-ra8d2"]  # type: ignore[index]
        _expect("recovery_elf" in ek_res, "expected recovery_elf when post_power_cycle_halt is active")
        cases = {c["app_name"]: c for c in ek_res["cases"]}
        _expect_eq(cases["rtt_demo"]["mode"], "rtt_scrape")
        _expect_eq(cases["rtt_demo"]["rtt_buf_symbol"], "s_rtt_up_buf")
        _expect_eq(cases["eth_echo"]["mode"], "hil_eth_tcp")
        _expect_eq(cases["eth_echo"]["board_ip"], "192.168.1.42")
        _expect_eq(cases["lpm_demo"]["post_power_cycle_halt"], True)
        _expect_eq(ek_res["recovery_elf"], f"{cases['blink']['artifact_key']}.elf")

    def test_rejects_post_por_without_blink_recovery(self) -> None:
        cfg = _base_config()
        ek = cfg["hil"]["ek-ra8d2"]  # type: ignore[index]
        ek["selectors"] = {
            "roots": ["examples/ek_ra8d2"],
            "modes": ["uart_scrape"],
            "exclude": {},
        }
        _expect_config_error(
            "requires active blink recovery case",
            lambda: vcc.validate_ci_config(self._write_cfg(cfg), self.root),
        )



class SinglePinConfigTests(unittest.TestCase):
    """Verify tools/eil_harness/build.zig.zon is sole emulator pin and legacy emulator block is rejected."""

    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.root = Path(self._tmp.name)
        _write_app(self.root, "examples/a/blink", 'HIL_MODE=jlink_memprobe\nHIL_PROBE_SYMBOL="g_a"\n')
        _write_app(self.root, "examples/fpb_ra8e1/blink_fpb_ra8e1", 'HIL_MODE=jlink_memprobe\nHIL_PROBE_SYMBOL="g_8e1"\n')
        _write_app(self.root, "examples/fpb_ra4t1/blink_fpb_ra4t1", 'HIL_MODE=jlink_memprobe\nHIL_PROBE_SYMBOL="g_4t1"\n')

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def _write_cfg(self, cfg: dict[str, object]) -> Path:
        p = self.root / "ci-config.json"
        p.write_text(json.dumps(cfg, indent=2), encoding="utf-8")
        return p

    def _write_harness_zon(self, sha: str) -> None:
        zon = self.root / "tools" / "eil_harness" / "build.zig.zon"
        zon.parent.mkdir(parents=True, exist_ok=True)
        zon.write_text(
            f'''.{{
    .name = .eil_harness,
    .dependencies = .{{
        .ra8_emulator = .{{
            .url = "https://github.com/bsikar/ra8-emulator/archive/{sha}.tar.gz",
            .hash = "ra8_emulator-0.1.0-test",
        }},
    }},
}}
''',
            encoding="utf-8",
        )

    def test_reads_sole_pin_from_eil_harness_zon(self) -> None:
        """tools/eil_harness/build.zig.zon is validated as the sole emulator pin."""
        sha = "a53bee1334bfb390b71d82e749693ee69f734f74"
        self._write_harness_zon(sha)
        res = vcc.validate_ci_config(self._write_cfg(_base_config()), self.root)
        _expect_eq(res["eil_harness_commit"], sha)

    def test_rejects_legacy_emulator_section_in_ci_config(self) -> None:
        """A legacy top-level emulator block in ci-config.json fails closed."""
        cfg = _base_config()
        cfg["emulator"] = {"commit": "a" * 40, "eil_engine": "legacy"}
        _expect_config_error(
            "legacy 'emulator' section",
            lambda: vcc.validate_ci_config(self._write_cfg(cfg), self.root),
        )


if __name__ == "__main__":
    unittest.main()
