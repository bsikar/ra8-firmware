#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Unit tests for ci/hil-lanes.json, scripts/hil/hil_lane_guard.py, and lane resolution."""

from __future__ import annotations

import json
import os
import re
import stat
import sys
import tempfile
import unittest
from collections.abc import Callable
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(REPO_ROOT / "ci"))

import hil_lane_guard as hlg  # noqa: E402
import hil_lane_schema  # noqa: E402 -- local HIL guard module
import validate_ci_config as vcc  # noqa: E402 -- local CI config module

LANES_PATH = REPO_ROOT / "ci" / "hil-lanes.json"
CI_CONFIG_PATH = REPO_ROOT / "ci" / "ci-config.json"


def _expect(cond: object, msg: str) -> None:
    if not cond:
        raise AssertionError(msg)


def _expect_eq(actual: object, expected: object) -> None:
    if actual != expected:
        msg = f"expected {expected!r}, got {actual!r}"
        raise AssertionError(msg)


def _expect_schema_error(pattern: str, fn: Callable[[], object]) -> None:
    try:
        fn()
    except hlg.LaneSchemaError as exc:
        if not re.search(pattern, str(exc)):
            msg = f"LaneSchemaError {str(exc)!r} did not match {pattern!r}"
            raise AssertionError(msg) from exc
        return
    msg = f"expected LaneSchemaError matching {pattern!r}"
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


def _write_exec(path: Path, body: str) -> Path:
    path.write_text(body, encoding="utf-8")
    path.chmod(path.stat().st_mode | stat.S_IXUSR)
    return path


class RealLaneDeclarationTests(unittest.TestCase):
    """Validate committed ci/hil-lanes.json against live repo files and pins.env."""

    def test_committed_lanes_schema_and_pins_env_parity(self) -> None:
        """Committed ci/hil-lanes.json validates and matches coprocessor/esp32c6/pins.env."""
        cfg = hlg.validate_lanes_config(LANES_PATH, REPO_ROOT, check_pins_env=True)
        _expect_eq(cfg["schema_version"], 1)

        default_info = hlg.resolve_lane(cfg, "ek-ra8d2", lane_name="hil")
        _expect_eq(default_info["lane"], "default")
        _expect_eq(default_info["required_sw4_profile"], "default")
        _expect_eq(default_info["required_sw4_switches"]["4"], "ON")
        _expect(default_info["coprocessor_probe"] is None, "default lane has no coprocessor probe")

        c6_info = hlg.resolve_lane(cfg, "ek-ra8d2", lane_name="c6")
        _expect_eq(c6_info["lane"], "c6")
        _expect_eq(c6_info["required_sw4_profile"], "c6")
        _expect_eq(c6_info["required_sw4_switches"]["1"], "OFF")
        _expect_eq(c6_info["required_sw4_switches"]["2"], "OFF")
        _expect_eq(c6_info["required_sw4_switches"]["3"], "ON")
        _expect_eq(c6_info["required_sw4_switches"]["4"], "OFF")
        coproc = c6_info["coprocessor_probe"]
        _expect(isinstance(coproc, dict), "c6 lane must declare coprocessor_probe")
        _expect_eq(coproc["probe_app"], "c6_spi_probe")
        _expect_eq(coproc["on_absent"], "SKIP")

    def test_dynamic_c6_discovery_matches_live_directory(self) -> None:
        """Dynamic C6 discovery matches every hw_validated_c6 app with a live verify.zon."""
        cfg = hlg.validate_lanes_config(LANES_PATH, REPO_ROOT, check_pins_env=True)
        discovered = hlg.discover_lane_apps(cfg, "ek-ra8d2", "c6", REPO_ROOT)
        ci_cfg = json.loads(CI_CONFIG_PATH.read_text(encoding="utf-8"))
        excludes = ci_cfg["hil"]["ek-ra8d2"]["selectors"]["exclude"]
        expected_live = sorted(
            app_id
            for app_id, reason in excludes.items()
            if str(reason).startswith("bucket: hw_validated_c6")
            and (REPO_ROOT / app_id / "verify.zon").is_file()
        )
        _expect(len(discovered) >= 1, "expected at least one C6 app")
        _expect_eq(discovered, expected_live)

    def test_validate_ci_config_resolves_default_and_c6_lanes(self) -> None:
        """validate_ci_config resolves both default and dynamically discovered c6 manifests."""
        raw_cfg = json.loads(CI_CONFIG_PATH.read_text(encoding="utf-8"))
        default_manifest = vcc.resolve_board_hil_lane(
            raw_cfg, "ek-ra8d2", REPO_ROOT, lane="default"
        )
        _expect_eq(default_manifest["lane"], "default")
        _expect_eq(default_manifest["sw4_profile"], "default")
        _expect("coprocessor_probe" not in default_manifest, "default manifest has no coproc probe")

        c6_manifest = vcc.resolve_board_hil_lane(raw_cfg, "ek-ra8d2", REPO_ROOT, lane="c6")
        _expect_eq(c6_manifest["lane"], "c6")
        _expect_eq(c6_manifest["sw4_profile"], "c6")
        _expect(isinstance(c6_manifest.get("coprocessor_probe"), dict), "missing coproc probe")
        _expect(
            str(c6_manifest["coprocessor_probe"]["probe_elf"]).endswith("c6_spi_probe.elf"),
            "probe_elf should resolve to c6_spi_probe.elf",
        )
        c6_ids = [c["id"] for c in c6_manifest["cases"]]
        live_c6 = hlg.discover_lane_apps(
            hlg.validate_lanes_config(LANES_PATH, REPO_ROOT), "ek-ra8d2", "c6", REPO_ROOT
        )
        _expect_eq(c6_ids, live_c6)


class Sw4VerificationTests(unittest.TestCase):
    """Test SW4 verification sources, mismatch CONFIG_ERROR, and operator confirmation."""

    def setUp(self) -> None:
        """Load committed lanes config and create a temp workspace for fixtures."""
        self._tmp = tempfile.TemporaryDirectory()
        self.tmp = Path(self._tmp.name)
        self.cfg = hlg.validate_lanes_config(LANES_PATH, REPO_ROOT, check_pins_env=True)

    def tearDown(self) -> None:
        """Remove temporary fixture directory."""
        self._tmp.cleanup()

    def test_unverified_sw4_fails_closed_with_config_error(self) -> None:
        """Missing SW4 confirmation/rig/probe returns CONFIG_ERROR (78), never PASS or FAIL."""
        res = hlg.verify_sw4(self.cfg, "ek-ra8d2", "c6", hlg.Sw4VerifyOptions(env={}))
        _expect_eq(res["verdict"], "CONFIG_ERROR")
        _expect_eq(res["exit_code"], hlg.EXIT_CONFIG_ERROR)
        _expect_eq(res["verification_source"], "unverified")
        _expect(res["operator_confirmed"] is False, "operator_confirmed must be False")

    def test_operator_confirmation_match_and_mismatch(self) -> None:
        """--sw4-confirmed accepts canonical names/aliases and rejects wrong lane profiles."""
        ok = hlg.verify_sw4(
            self.cfg, "ek-ra8d2", "default", hlg.Sw4VerifyOptions(sw4_confirmed="hil", env={})
        )
        _expect_eq(ok["verdict"], "PASS")
        _expect_eq(ok["exit_code"], hlg.EXIT_PASS)
        _expect(ok["operator_confirmed"] is True, "expected operator_confirmed=True")
        _expect_eq(ok["operator_confirmed_profile"], "default")
        _expect_eq(ok["verification_source"], "operator_confirmed")

        ok_c6 = hlg.verify_sw4(
            self.cfg, "ek-ra8d2", "c6", hlg.Sw4VerifyOptions(sw4_confirmed="c6", env={})
        )
        _expect_eq(ok_c6["verdict"], "PASS")
        _expect_eq(ok_c6["operator_confirmed_profile"], "c6")

        bad = hlg.verify_sw4(
            self.cfg, "ek-ra8d2", "c6", hlg.Sw4VerifyOptions(sw4_confirmed="default", env={})
        )
        _expect_eq(bad["verdict"], "CONFIG_ERROR")
        _expect_eq(bad["exit_code"], hlg.EXIT_CONFIG_ERROR)

        bad_unknown = hlg.verify_sw4(
            self.cfg, "ek-ra8d2", "c6", hlg.Sw4VerifyOptions(sw4_confirmed="bogus", env={})
        )
        _expect_eq(bad_unknown["verdict"], "CONFIG_ERROR")
        _expect_eq(bad_unknown["exit_code"], hlg.EXIT_CONFIG_ERROR)

    def test_env_and_switch_map_verification(self) -> None:
        """RA8_HIL_SW4_PROFILE and explicit switch assignments validate match and mismatch."""
        ok = hlg.verify_sw4(
            self.cfg,
            "ek-ra8d2",
            "c6",
            hlg.Sw4VerifyOptions(
                env={"RA8_HIL_SW4_STATE": "SW4-1=OFF,SW4-2=OFF,SW4-3=ON,SW4-4=OFF"}
            ),
        )
        _expect_eq(ok["verdict"], "PASS")
        _expect_eq(ok["exit_code"], hlg.EXIT_PASS)
        _expect_eq(ok["verification_source"], "rig_env")

        bad = hlg.verify_sw4(
            self.cfg,
            "ek-ra8d2",
            "c6",
            hlg.Sw4VerifyOptions(
                env={"RA8_HIL_SW4_STATE": "SW4-1=OFF,SW4-2=OFF,SW4-3=OFF,SW4-4=ON"}
            ),
        )
        _expect_eq(bad["verdict"], "CONFIG_ERROR")
        _expect_eq(bad["exit_code"], hlg.EXIT_CONFIG_ERROR)
        _expect("SW4-3" in str(bad["reason"]), "reason should cite mismatched SW4-3")

    def test_rig_file_and_deployment_file_verification(self) -> None:
        """Rig JSON/env files and deployment YAML board sw4_profile are honored."""
        rig_json = self.tmp / "sw4.json"
        rig_json.write_text(
            json.dumps({"boards": {"ek-ra8d2": {"sw4_profile": "c6"}}}),
            encoding="utf-8",
        )
        ok = hlg.verify_sw4(
            self.cfg, "ek-ra8d2", "c6", hlg.Sw4VerifyOptions(rig_sw4_file=rig_json, env={})
        )
        _expect_eq(ok["verdict"], "PASS")
        _expect_eq(ok["verification_source"], "rig_config")

        bad = hlg.verify_sw4(
            self.cfg, "ek-ra8d2", "default", hlg.Sw4VerifyOptions(rig_sw4_file=rig_json, env={})
        )
        _expect_eq(bad["verdict"], "CONFIG_ERROR")
        _expect_eq(bad["exit_code"], hlg.EXIT_CONFIG_ERROR)

        rig_env = self.tmp / "sw4.env"
        rig_env.write_text("RA8_SW4_1=ON\nRA8_SW4_2=OFF\nRA8_SW4_3=ON\nRA8_SW4_4=ON\n")
        ok_env = hlg.verify_sw4(
            self.cfg, "ek-ra8d2", "default", hlg.Sw4VerifyOptions(rig_sw4_file=rig_env, env={})
        )
        _expect_eq(ok_env["verdict"], "PASS")

        dep_yml = self.tmp / "deployment.yml"
        dep_yml.write_text("targets:\n  ek-ra8d2:\n    sw4_profile: default\n", encoding="utf-8")
        ok_dep = hlg.verify_sw4(
            self.cfg, "ek-ra8d2", "default", hlg.Sw4VerifyOptions(deployment_file=dep_yml, env={})
        )
        _expect_eq(ok_dep["verdict"], "PASS")
        _expect_eq(ok_dep["verification_source"], "deployment_config")

    def test_automated_probe_and_conflict_with_operator_confirmation(self) -> None:
        """Automated SW4 probe passes on match, errors on mismatch, and beats wrong confirm."""
        probe_c6 = _write_exec(
            self.tmp / "probe_c6.sh",
            '#!/bin/sh\necho \'{"switches": {"1": "OFF", "2": "OFF", "3": "ON", "4": "OFF"}}\'\n',
        )
        ok = hlg.verify_sw4(
            self.cfg,
            "ek-ra8d2",
            "c6",
            hlg.Sw4VerifyOptions(sw4_probe_cmd=str(probe_c6), sw4_confirmed="c6", env={}),
        )
        _expect_eq(ok["verdict"], "PASS")
        _expect_eq(ok["verification_source"], "automated_probe+operator_confirmed")
        _expect(ok["operator_confirmed"] is True, "expected operator_confirmed=True")

        # Operator confirms default, but hardware probe actually sees c6 -> CONFIG_ERROR.
        conflict = hlg.verify_sw4(
            self.cfg,
            "ek-ra8d2",
            "default",
            hlg.Sw4VerifyOptions(sw4_probe_cmd=str(probe_c6), sw4_confirmed="default", env={}),
        )
        _expect_eq(conflict["verdict"], "CONFIG_ERROR")
        _expect_eq(conflict["exit_code"], hlg.EXIT_CONFIG_ERROR)

        probe_fail = _write_exec(self.tmp / "probe_fail.sh", "#!/bin/sh\necho err >&2\nexit 1\n")
        err = hlg.verify_sw4(
            self.cfg,
            "ek-ra8d2",
            "c6",
            hlg.Sw4VerifyOptions(sw4_probe_cmd=str(probe_fail), env={}),
        )
        _expect_eq(err["verdict"], "CONFIG_ERROR")
        _expect_eq(err["exit_code"], hlg.EXIT_CONFIG_ERROR)

    def test_board_without_sw4_is_not_applicable(self) -> None:
        """FPB boards without SW4 DIP switches pass automatically as not_applicable."""
        res = hlg.verify_sw4(self.cfg, "fpb-ra8e1", "default", hlg.Sw4VerifyOptions(env={}))
        _expect_eq(res["verdict"], "PASS")
        _expect_eq(res["verification_source"], "not_applicable")


class SyntheticLaneDiscoveryAndDriftTests(unittest.TestCase):
    """Verify dynamic discovery with added/removed apps and pins.env drift rejection."""

    def setUp(self) -> None:
        """Create an isolated temporary repo copy for dynamic discovery tests."""
        self._tmp = tempfile.TemporaryDirectory()
        self.root = Path(self._tmp.name)
        (self.root / "ci").mkdir(parents=True)
        (self.root / "coprocessor/esp32c6").mkdir(parents=True)
        (self.root / "ci/hil-lanes.json").write_text(
            LANES_PATH.read_text(encoding="utf-8"),
            encoding="utf-8",
        )
        (self.root / "coprocessor/esp32c6/pins.env").write_text(
            "RA8_SW4_1=OFF\nRA8_SW4_2=OFF\nRA8_SW4_3=ON\nRA8_SW4_4=OFF\n",
            encoding="utf-8",
        )

    def tearDown(self) -> None:
        """Clean up synthetic repo directory."""
        self._tmp.cleanup()

    def test_pins_env_drift_fails_schema_validation(self) -> None:
        """Changing RA8_SW4_3 in pins.env without updating hil-lanes.json fails validation."""
        (self.root / "coprocessor/esp32c6/pins.env").write_text(
            "RA8_SW4_1=OFF\nRA8_SW4_2=OFF\nRA8_SW4_3=OFF\nRA8_SW4_4=OFF\n",
            encoding="utf-8",
        )
        _expect_schema_error(
            "disagrees with coprocessor/esp32c6/pins.env",
            lambda: hlg.validate_lanes_config(
                self.root / "ci/hil-lanes.json", self.root, check_pins_env=True
            ),
        )

    def test_dynamic_discovery_picks_up_added_and_removed_c6_apps(self) -> None:
        """Adding or removing a C6 app directory updates discovery without config changes."""
        lanes_path = self.root / "ci/hil-lanes.json"
        raw = json.loads(lanes_path.read_text(encoding="utf-8"))
        c6_lane = raw["boards"]["ek-ra8d2"]["lanes"]["c6"]
        c6_lane["app_roots"] = ["examples/ek_ra8d2/hw_validated/c6"]
        c6_lane["coprocessor_probe"]["probe_case_id"] = (
            "examples/ek_ra8d2/hw_validated/c6/c6_spi_probe"
        )
        lanes_path.write_text(json.dumps(raw, indent=2), encoding="utf-8")

        cfg = hlg.validate_lanes_config(lanes_path, self.root, check_pins_env=True)
        _write_app(
            self.root,
            "examples/ek_ra8d2/hw_validated/c6/c6_spi_probe",
            'HIL_MODE=uart_scrape\nHIL_EXPECT="c6_probe: PASS esp-hosted link up"\n',
        )
        _write_app(
            self.root,
            "examples/ek_ra8d2/hw_validated/c6/c6_brand_new_radio",
            'HIL_MODE=uart_scrape\nHIL_EXPECT="new_radio: PASS ready"\n',
        )
        first = hlg.discover_lane_apps(cfg, "ek-ra8d2", "c6", self.root)
        _expect_eq(
            first,
            [
                "examples/ek_ra8d2/hw_validated/c6/c6_brand_new_radio",
                "examples/ek_ra8d2/hw_validated/c6/c6_spi_probe",
            ],
        )

        # Adding a third app is discovered immediately.
        _write_app(
            self.root,
            "examples/ek_ra8d2/hw_validated/c6/c6_third_app",
            "HIL_MODE=c6_camera_livestream\nHIL_SELF_BUILD=1\n",
        )
        second = hlg.discover_lane_apps(cfg, "ek-ra8d2", "c6", self.root)
        _expect_eq(len(second), 3)
        _expect("examples/ek_ra8d2/hw_validated/c6/c6_third_app" in second, "missing third app")

        # Removing an app drops it immediately.
        (self.root / "examples/ek_ra8d2/hw_validated/c6/c6_brand_new_radio/verify.zon").unlink()
        third = hlg.discover_lane_apps(cfg, "ek-ra8d2", "c6", self.root)
        _expect_eq(
            third,
            [
                "examples/ek_ra8d2/hw_validated/c6/c6_spi_probe",
                "examples/ek_ra8d2/hw_validated/c6/c6_third_app",
            ],
        )

    def test_mixed_lane_case_ids_rejected(self) -> None:
        """Mixing default/hil and c6 cases in one manifest fails lane resolution."""
        lanes_path = self.root / "ci/hil-lanes.json"
        raw = json.loads(lanes_path.read_text(encoding="utf-8"))
        ek_lanes = raw["boards"]["ek-ra8d2"]["lanes"]
        ek_lanes["default"]["app_roots"] = ["examples/ek_ra8d2/hw_validated/hil"]
        ek_lanes["c6"]["app_roots"] = ["examples/ek_ra8d2/hw_validated/c6"]
        ek_lanes["c6"]["coprocessor_probe"]["probe_case_id"] = (
            "examples/ek_ra8d2/hw_validated/c6/c6_spi_probe"
        )
        lanes_path.write_text(json.dumps(raw, indent=2), encoding="utf-8")

        cfg = hlg.validate_lanes_config(lanes_path, self.root, check_pins_env=True)
        _expect_schema_error(
            "mixes cases from incompatible lanes",
            lambda: hlg.resolve_lane(
                cfg,
                "ek-ra8d2",
                case_ids=[
                    "examples/ek_ra8d2/hw_validated/hil/blink",
                    "examples/ek_ra8d2/hw_validated/c6/c6_spi_probe",
                ],
            ),
        )

    def test_write_summary_records_sw4_and_skip_counts(self) -> None:
        """write_run_summary writes atomic JSON with SW4 confirmation and SKIP counts."""
        out = self.root / "summary.json"
        sw4 = hlg.verify_sw4(
            hlg.validate_lanes_config(self.root / "ci/hil-lanes.json", self.root),
            "ek-ra8d2",
            "c6",
            hlg.Sw4VerifyOptions(sw4_confirmed="c6", env={}),
        )
        hlg.write_run_summary(
            out,
            hlg.RunSummarySpec(
                verdict="SKIP",
                exit_code=0,
                board="ek-ra8d2",
                lane="c6",
                sw4=sw4,
                coprocessor_probe={"device": "esp32c6", "status": "ABSENT"},
                cases=[
                    {"id": "examples/ek_ra8d2/hw_validated/c6/c6_a", "verdict": "SKIP"},
                    {"id": "examples/ek_ra8d2/hw_validated/c6/c6_b", "verdict": "SKIP"},
                ],
                skip_reason="esp32c6_coprocessor_absent",
            ),
        )
        loaded = json.loads(out.read_text(encoding="utf-8"))
        _expect_eq(loaded["verdict"], "SKIP")
        _expect_eq(loaded["counts"], {"total": 2, "passed": 0, "failed": 0, "skipped": 2})
        _expect(loaded["sw4"]["operator_confirmed"] is True, "missing operator_confirmed")
        _expect_eq(loaded["sw4"]["operator_confirmed_profile"], "c6")
        leftovers = [p for p in self.root.iterdir() if p.name.startswith(".hil-summary.")]
        _expect(not leftovers, "atomic temp summary file left behind")

    def test_rejects_boolean_schema_and_pins_env_escape(self) -> None:
        """Boolean schema_version/exit_code traps and pins_env_source escapes fail closed."""
        cfg_path = self.root / "ci/hil-lanes.json"
        base = json.loads(cfg_path.read_text(encoding="utf-8"))

        bad_schema = json.loads(json.dumps(base))
        bad_schema["schema_version"] = True
        p_bool = self.root / "ci/bad-bool-schema.json"
        p_bool.write_text(json.dumps(bad_schema), encoding="utf-8")
        _expect_schema_error(
            "unsupported lanes schema_version",
            lambda: hlg.validate_lanes_config(p_bool, self.root),
        )

        bad_verdict = json.loads(json.dumps(base))
        bad_verdict["verdicts"]["PASS"]["exit_code"] = False
        p_verdict = self.root / "ci/bad-bool-verdict.json"
        p_verdict.write_text(json.dumps(bad_verdict), encoding="utf-8")
        _expect_schema_error(
            "verdicts.PASS.exit_code must be 0",
            lambda: hlg.validate_lanes_config(p_verdict, self.root),
        )

        # pins_env_source traversal outside repo root rejected even if target exists.
        outside_env = self.root.parent / "outside_pins.env"
        outside_env.write_text("RA8_SW4_1=ON\n", encoding="utf-8")
        try:
            bad_pins = json.loads(json.dumps(base))
            bad_pins["boards"]["ek-ra8d2"]["sw4_profiles"]["c6"]["pins_env_source"] = (
                "../outside_pins.env"
            )
            p_pins = self.root / "ci/bad-pins-escape.json"
            p_pins.write_text(json.dumps(bad_pins), encoding="utf-8")
            _expect_schema_error(
                "escapes repo root",
                lambda: hlg.validate_lanes_config(p_pins, self.root, check_pins_env=True),
            )
        finally:
            outside_env.unlink(missing_ok=True)

        # CRLF pins.env parses cleanly.
        crlf_env = self.root / "crlf_pins.env"
        crlf_env.write_text("RA8_SW4_1=ON\r\nRA8_SW4_2=OFF\r\n", encoding="utf-8")
        parsed = hil_lane_schema.parse_pins_env_sw4(crlf_env)
        _expect_eq(parsed, {"1": "ON", "2": "OFF"})


if __name__ == "__main__":
    # Strip caller SW4 env vars so tests run deterministically on any host.
    for key in list(os.environ):
        if key.startswith("RA8_HIL_SW4_"):
            os.environ.pop(key, None)
    unittest.main()
