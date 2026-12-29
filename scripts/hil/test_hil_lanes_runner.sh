#!/bin/bash -p
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# End-to-end mock runner tests for SW4 pre-flight checks (CONFIG_ERROR) and
# dynamic C6 tier clean-SKIP behavior in run_hil_suite.sh / run_main_hil.sh.
set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
repo_root="$(cd -- "${script_dir}/../.." && pwd -P)"
suite_script="${script_dir}/run_hil_suite.sh"
main_script="${script_dir}/run_main_hil.sh"

# Strip inherited SW4 / C6 env vars so tests are completely deterministic.
unset RA8_HIL_SW4_PROFILE RA8_HIL_SW4_STATE RA8_HIL_SW4_CONFIRMED \
  RA8_HIL_SW4_PROBE_CMD RA8_HIL_RIG_SW4_FILE RA8_HIL_C6_ATTACHED \
  RA8_HIL_COPROCESSOR_PROBE_CMD

tmp_dir="$(mktemp -d "${TMPDIR:-/tmp}/ra8_hil_lanes_test.XXXXXX")"
# shellcheck disable=SC2329  # invoked via EXIT trap
cleanup() {
  rm -rf "$tmp_dir"
}
trap cleanup EXIT

fake_ra8_ci="${tmp_dir}/fake_ra8_ci.sh"
cat >"$fake_ra8_ci" <<'EOF'
#!/bin/bash -p
set -euo pipefail
printf '%s\n' "$*" >>"${FAKE_RA8_CI_LOG:?}"
case "${2:-}" in
  take) printf '{"ticket":{"BoardID":"%s"}}\n' "${3:-}" ;;
  status) printf '{"BoardID":"%s","Phase":"active"}\n' "${3:-}" ;;
  checkpoint) printf '{"BoardID":"%s","Phase":"draining"}\n' "${3:-}" ;;
  free) printf '{"BoardID":"%s","Phase":"ready"}\n' "${3:-}" ;;
  *) exit 2 ;;
esac
EOF
chmod +x "$fake_ra8_ci"

fake_probe="${tmp_dir}/fake_probe.sh"
cat >"$fake_probe" <<'EOF'
#!/bin/bash -p
set -euo pipefail
printf '%s\n' "$*" >>"${FAKE_PROBE_LOG:?}"
EOF
chmod +x "$fake_probe"

fake_uart="${tmp_dir}/fake_uart.sh"
cat >"$fake_uart" <<'EOF'
#!/bin/bash -p
set -euo pipefail
printf '%s\n' "$*" >>"${FAKE_UART_LOG:?}"
case "${FAKE_UART_MODE:-pass}" in
  pass)
    echo "c6_probe: PASS esp-hosted link up mode=3"
    exit 0
    ;;
  absent)
    echo "c6_probe: EK-RA8D2 <-> ESP32-C6 esp-hosted SPI probe"
    echo "c6_probe: FAIL no esp-hosted frame mode=2 xfers=24 data=0 idle=0"
    exit 1
    ;;
  hardfault)
    echo "HardFault in c6_probe"
    exit 1
    ;;
esac
EOF
chmod +x "$fake_uart"

fake_camera="${tmp_dir}/fake_camera.sh"
cat >"$fake_camera" <<'EOF'
#!/bin/bash -p
set -euo pipefail
printf '%s\n' "$*" >>"${FAKE_CAMERA_LOG:?}"
EOF
chmod +x "$fake_camera"

fake_post_check="${tmp_dir}/fake_post_check.sh"
cat >"$fake_post_check" <<'EOF'
#!/bin/bash -p
set -euo pipefail
printf '{"passed":true}\n'
EOF
chmod +x "$fake_post_check"

deploy_yml="${tmp_dir}/deployment.yml"
printf 'version: 1\ntargets: {}\n' >"$deploy_yml"

assert_eq() {
  local expected="$1" actual="$2" msg="$3"
  if [ "$expected" != "$actual" ]; then
    echo "FAIL: $msg (expected='$expected', actual='$actual')" >&2
    exit 1
  fi
}

# Build a synthetic repo with 3 dynamically discoverable C6 apps + default blink.
synth="${tmp_dir}/synth_repo"
mkdir -p \
  "${synth}/ci" \
  "${synth}/coprocessor/esp32c6" \
  "${synth}/examples/ek_ra8d2/hw_validated/hil/blink/build" \
  "${synth}/examples/ek_ra8d2/hw_validated/c6/c6_spi_probe/build" \
  "${synth}/examples/ek_ra8d2/hw_validated/c6/c6_dynamic_radio/build" \
  "${synth}/examples/ek_ra8d2/hw_validated/c6/c6_dynamic_cam" \
  "${synth}/examples/fpb_ra8e1/blink/build" \
  "${synth}/examples/fpb_ra4t1/blink/build"

python3 - "${repo_root}/ci/hil-lanes.json" "${synth}/ci/hil-lanes.json" <<'PY'
import json, sys
from pathlib import Path
cfg = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
ek_lanes = cfg["boards"]["ek-ra8d2"]["lanes"]
ek_lanes["default"]["app_roots"] = ["examples/ek_ra8d2/hw_validated/hil"]
ek_lanes["c6"]["app_roots"] = ["examples/ek_ra8d2/hw_validated/c6"]
ek_lanes["c6"]["coprocessor_probe"]["probe_case_id"] = (
    "examples/ek_ra8d2/hw_validated/c6/c6_spi_probe"
)
Path(sys.argv[2]).write_text(json.dumps(cfg, indent=2) + "\n", encoding="utf-8")
PY
printf 'RA8_SW4_1=OFF\nRA8_SW4_2=OFF\nRA8_SW4_3=ON\nRA8_SW4_4=OFF\n' \
  >"${synth}/coprocessor/esp32c6/pins.env"

cat >"${synth}/ci/ci-config.json" <<'JSON'
{
  "schema_version": 1,
  "hil": {
    "ek-ra8d2": {
      "uart_device": "/dev/serial/by-id/usb-SEGGER_J-Link_001086567198-if00",
      "uart_baud": 115200,
      "lease_duration": "30m",
      "selectors": {
        "roots": ["examples/ek_ra8d2/hw_validated/hil"],
        "modes": ["jlink_memprobe", "uart_scrape"],
        "exclude": {}
      },
      "cases": []
    },
    "fpb-ra8e1": {
      "uart_device": null,
      "uart_baud": 115200,
      "lease_duration": "15m",
      "selectors": { "roots": ["examples/fpb_ra8e1"], "modes": ["jlink_memprobe"], "exclude": {} },
      "cases": []
    },
    "fpb-ra4t1": {
      "uart_device": null,
      "uart_baud": 115200,
      "lease_duration": "15m",
      "selectors": { "roots": ["examples/fpb_ra4t1"], "modes": ["jlink_memprobe"], "exclude": {} },
      "cases": []
    }
  }
}
JSON

printf '.{ .schema_version = 1, .shared = .{ .lanes = .{"ek-ra8d2"}, .mode = .jlink_memprobe, .memprobe = .{ .symbol = "g_blink_tick" } } }\n' \
  >"${synth}/examples/ek_ra8d2/hw_validated/hil/blink/verify.zon"
printf '.{ .schema_version = 1, .shared = .{ .lanes = .{"ek-ra8d2:c6"}, .mode = .uart_scrape, .expect = "c6_probe: PASS esp-hosted link up", .expect_negative = .{ "c6_probe: FAIL", "HardFault" }, .hil_timeout_s = 15 } }\n' \
  >"${synth}/examples/ek_ra8d2/hw_validated/c6/c6_spi_probe/verify.zon"
printf '.{ .schema_version = 1, .shared = .{ .lanes = .{"ek-ra8d2:c6"}, .mode = .uart_scrape, .expect = "c6_dynamic_radio: PASS ready", .hil_timeout_s = 15 } }\n' \
  >"${synth}/examples/ek_ra8d2/hw_validated/c6/c6_dynamic_radio/verify.zon"
printf '.{ .schema_version = 1, .shared = .{ .lanes = .{"ek-ra8d2:c6"}, .mode = .c6_camera_livestream, .self_build = true, .camera_livestream = .{ .frame_width = 320, .frame_height = 240 } } }\n' \
  >"${synth}/examples/ek_ra8d2/hw_validated/c6/c6_dynamic_cam/verify.zon"
printf '.{ .schema_version = 1, .shared = .{ .lanes = .{"fpb-ra8e1"}, .mode = .jlink_memprobe, .memprobe = .{ .symbol = "g_blink_tick" } } }\n' \
  >"${synth}/examples/fpb_ra8e1/blink/verify.zon"
printf '.{ .schema_version = 1, .shared = .{ .lanes = .{"fpb-ra4t1"}, .mode = .jlink_memprobe, .memprobe = .{ .symbol = "g_blink_tick" } } }\n' \
  >"${synth}/examples/fpb_ra4t1/blink/verify.zon"

printf 'ELF-BLINK\n' >"${synth}/examples/ek_ra8d2/hw_validated/hil/blink/build/blink.elf"
printf 'ELF-PROBE\n' >"${synth}/examples/ek_ra8d2/hw_validated/c6/c6_spi_probe/build/c6_spi_probe.elf"
printf 'ELF-RADIO\n' >"${synth}/examples/ek_ra8d2/hw_validated/c6/c6_dynamic_radio/build/c6_dynamic_radio.elf"

# Scenario 1: Default lane with mismatched SW4 (c6) -> exit 78 CONFIG_ERROR before lease/flash.
s1="${tmp_dir}/s1"
mkdir -p "$s1"
set +e
FAKE_RA8_CI_LOG="${s1}/ra8.log" FAKE_PROBE_LOG="${s1}/probe.log" \
  "$suite_script" \
  --board ek-ra8d2 --lane default --repo-root "$synth" \
  --sw4-confirmed c6 \
  --state-file "${s1}/suite.state" \
  --summary-file "${s1}/summary.json" \
  --ra8-ci "$fake_ra8_ci" --probe-script "$fake_probe" \
  --deployment-file "$deploy_yml" >"${s1}/stdout.log" 2>"${s1}/stderr.log"
rc=$?
set -e
assert_eq "78" "$rc" "scenario 1 mismatched SW4 exit code"
[ ! -f "${s1}/ra8.log" ] || { echo "FAIL: scenario 1 acquired lease on SW4 mismatch" >&2; exit 1; }
[ ! -f "${s1}/probe.log" ] || { echo "FAIL: scenario 1 flashed app on SW4 mismatch" >&2; exit 1; }
python3 - "${s1}/summary.json" <<'PY'
import json, sys
from pathlib import Path
s = json.loads(Path(sys.argv[1]).read_text())
assert s["verdict"] == "CONFIG_ERROR", s
assert s["exit_code"] == 78, s
assert s["sw4"]["required_profile"] == "default", s
assert s["sw4"]["operator_confirmed_profile"] == "c6", s
PY
echo "PASS: scenario 1 (default lane SW4 mismatch -> CONFIG_ERROR 78, zero flashes)"

# Scenario 2: C6 lane with unverified SW4 -> exit 78 CONFIG_ERROR before lease/probe/flash.
s2="${tmp_dir}/s2"
mkdir -p "$s2"
set +e
FAKE_RA8_CI_LOG="${s2}/ra8.log" FAKE_UART_LOG="${s2}/uart.log" \
  "$suite_script" \
  --board ek-ra8d2 --lane c6 --repo-root "$synth" \
  --state-file "${s2}/suite.state" \
  --summary-file "${s2}/summary.json" \
  --ra8-ci "$fake_ra8_ci" --uart-script "$fake_uart" \
  --deployment-file "$deploy_yml" >"${s2}/stdout.log" 2>"${s2}/stderr.log"
rc=$?
set -e
assert_eq "78" "$rc" "scenario 2 unverified SW4 on c6 lane exit code"
[ ! -f "${s2}/ra8.log" ] || { echo "FAIL: scenario 2 acquired lease without SW4 check" >&2; exit 1; }
[ ! -f "${s2}/uart.log" ] || { echo "FAIL: scenario 2 ran UART probe without SW4 check" >&2; exit 1; }
echo "PASS: scenario 2 (c6 lane unverified SW4 -> CONFIG_ERROR 78, zero flashes)"

# Scenario 3: Default lane with --sw4-confirmed hil (alias) -> PASS + confirmation recorded.
s3="${tmp_dir}/s3"
mkdir -p "$s3"
FAKE_RA8_CI_LOG="${s3}/ra8.log" FAKE_PROBE_LOG="${s3}/probe.log" \
  "$suite_script" \
  --board ek-ra8d2 --lane default --repo-root "$synth" \
  --sw4-confirmed hil \
  --state-file "${s3}/suite.state" \
  --summary-file "${s3}/summary.json" \
  --ra8-ci "$fake_ra8_ci" --probe-script "$fake_probe" \
  --deployment-file "$deploy_yml" >"${s3}/stdout.log" 2>"${s3}/stderr.log"
python3 - "${s3}/summary.json" <<'PY'
import json, sys
from pathlib import Path
s = json.loads(Path(sys.argv[1]).read_text())
assert s["verdict"] == "PASS", s
assert s["counts"] == {"total": 1, "passed": 1, "failed": 0, "skipped": 0}, s
assert s["sw4"]["operator_confirmed"] is True, s
assert s["sw4"]["operator_confirmed_profile"] == "default", s
assert s["sw4"]["verification_source"] == "operator_confirmed", s
PY
echo "PASS: scenario 3 (operator confirmation --sw4-confirmed hil recorded in summary)"

# Scenario 4: Automated SW4 probe match passes, and mismatch beats operator confirmation.
s4="${tmp_dir}/s4"
mkdir -p "$s4"
sw4_probe_default="${s4}/sw4_default.sh"
printf '#!/bin/sh\necho "SW4-1=ON,SW4-2=OFF,SW4-3=ON,SW4-4=ON"\n' >"$sw4_probe_default"
chmod +x "$sw4_probe_default"
sw4_probe_c6="${s4}/sw4_c6.sh"
printf '#!/bin/sh\necho "SW4-1=OFF,SW4-2=OFF,SW4-3=ON,SW4-4=OFF"\n' >"$sw4_probe_c6"
chmod +x "$sw4_probe_c6"

FAKE_RA8_CI_LOG="${s4}/ra8_ok.log" FAKE_PROBE_LOG="${s4}/probe_ok.log" \
  "$suite_script" \
  --board ek-ra8d2 --lane default --repo-root "$synth" \
  --sw4-probe-cmd "$sw4_probe_default" \
  --state-file "${s4}/ok.state" \
  --summary-file "${s4}/ok.json" \
  --ra8-ci "$fake_ra8_ci" --probe-script "$fake_probe" \
  --deployment-file "$deploy_yml" >/dev/null 2>&1

set +e
FAKE_RA8_CI_LOG="${s4}/ra8_bad.log" FAKE_PROBE_LOG="${s4}/probe_bad.log" \
  "$suite_script" \
  --board ek-ra8d2 --lane default --repo-root "$synth" \
  --sw4-probe-cmd "$sw4_probe_c6" \
  --sw4-confirmed default \
  --state-file "${s4}/bad.state" \
  --ra8-ci "$fake_ra8_ci" --probe-script "$fake_probe" \
  --deployment-file "$deploy_yml" >/dev/null 2>&1
rc=$?
set -e
assert_eq "78" "$rc" "scenario 4 automated SW4 probe mismatch exit code"
[ ! -f "${s4}/ra8_bad.log" ] || { echo "FAIL: scenario 4 leased board despite probe mismatch" >&2; exit 1; }
echo "PASS: scenario 4 (automated SW4 probe match/mismatch)"

# Scenario 5: C6 lane with matching SW4 and ABSENT co-processor -> clean SKIP for all 3 discovered apps.
s5="${tmp_dir}/s5"
mkdir -p "$s5"
FAKE_RA8_CI_LOG="${s5}/ra8.log" \
  FAKE_UART_LOG="${s5}/uart.log" \
  FAKE_UART_MODE=absent \
  FAKE_CAMERA_LOG="${s5}/cam.log" \
  "$suite_script" \
  --board ek-ra8d2 --lane c6 --repo-root "$synth" \
  --sw4-confirmed c6 \
  --state-file "${s5}/suite.state" \
  --summary-file "${s5}/summary.json" \
  --ra8-ci "$fake_ra8_ci" --uart-script "$fake_uart" --camera-script "$fake_camera" \
  --deployment-file "$deploy_yml" >"${s5}/stdout.log" 2>"${s5}/stderr.log"

assert_eq "1" "$(wc -l <"${s5}/uart.log" | tr -d ' ')" "scenario 5 only pre-tier c6_spi_probe ran"
[ ! -f "${s5}/cam.log" ] || { echo "FAIL: scenario 5 ran camera app when C6 absent" >&2; exit 1; }
[ ! -f "${s5}/suite.state" ] || { echo "FAIL: scenario 5 recorded skipped apps as passed" >&2; exit 1; }
grep -q '^HIL_SUMMARY verdict=SKIP exit_code=0 board=ek-ra8d2 lane=c6 passed=0 failed=0 skipped=3 total=3 ' "${s5}/stdout.log"
python3 - "${s5}/summary.json" <<'PY'
import json, sys
from pathlib import Path
s = json.loads(Path(sys.argv[1]).read_text())
assert s["verdict"] == "SKIP", s
assert s["exit_code"] == 0, s
assert s["skip_reason"] == "esp32c6_coprocessor_absent", s
assert s["counts"] == {"total": 3, "passed": 0, "failed": 0, "skipped": 3}, s
assert s["coprocessor_probe"]["status"] == "ABSENT", s
assert s["sw4"]["operator_confirmed"] is True and s["sw4"]["operator_confirmed_profile"] == "c6", s
ids = [c["id"] for c in s["cases"]]
assert ids == [
    "examples/ek_ra8d2/hw_validated/c6/c6_dynamic_cam",
    "examples/ek_ra8d2/hw_validated/c6/c6_dynamic_radio",
    "examples/ek_ra8d2/hw_validated/c6/c6_spi_probe",
], ids
assert all(c["verdict"] == "SKIP" for c in s["cases"]), s["cases"]
PY

# Also verify optional --skip-exit-code 77 on absent co-processor.
set +e
FAKE_RA8_CI_LOG="${s5}/ra8_77.log" \
  FAKE_UART_LOG="${s5}/uart_77.log" \
  FAKE_UART_MODE=absent \
  "$suite_script" \
  --board ek-ra8d2 --lane c6 --repo-root "$synth" \
  --sw4-confirmed c6 \
  --skip-exit-code 77 \
  --state-file "${s5}/suite77.state" \
  --ra8-ci "$fake_ra8_ci" --uart-script "$fake_uart" \
  --deployment-file "$deploy_yml" >/dev/null 2>&1
rc=$?
set -e
assert_eq "77" "$rc" "scenario 5 --skip-exit-code 77"
echo "PASS: scenario 5 (c6 absent -> clean SKIP for all 3 dynamically discovered apps)"

# Scenario 6: C6 lane with matching SW4 and PRESENT co-processor -> runs all 3 discovered apps.
s6="${tmp_dir}/s6"
mkdir -p "$s6"
FAKE_RA8_CI_LOG="${s6}/ra8.log" \
  FAKE_UART_LOG="${s6}/uart.log" \
  FAKE_UART_MODE=pass \
  FAKE_CAMERA_LOG="${s6}/cam.log" \
  "$suite_script" \
  --board ek-ra8d2 --lane c6 --repo-root "$synth" \
  --sw4-confirmed c6 \
  --state-file "${s6}/suite.state" \
  --summary-file "${s6}/summary.json" \
  --ra8-ci "$fake_ra8_ci" --uart-script "$fake_uart" --camera-script "$fake_camera" \
  --deployment-file "$deploy_yml" >"${s6}/stdout.log" 2>"${s6}/stderr.log"

[ -f "${s6}/cam.log" ] || { echo "FAIL: scenario 6 did not run c6_dynamic_cam" >&2; exit 1; }
python3 - "${s6}/summary.json" <<'PY'
import json, sys
from pathlib import Path
s = json.loads(Path(sys.argv[1]).read_text())
assert s["verdict"] == "PASS", s
assert s["counts"] == {"total": 3, "passed": 3, "failed": 0, "skipped": 0}, s
assert s["coprocessor_probe"]["status"] == "PRESENT", s
PY
echo "PASS: scenario 6 (c6 present -> runs all 3 dynamically discovered apps)"

# Scenario 7: C6 probe HardFault or missing ELF -> exit 1 FAIL (NEVER clean SKIP).
s7="${tmp_dir}/s7"
mkdir -p "$s7"
set +e
FAKE_RA8_CI_LOG="${s7}/ra8_hf.log" \
  FAKE_UART_LOG="${s7}/uart_hf.log" \
  FAKE_UART_MODE=hardfault \
  "$suite_script" \
  --board ek-ra8d2 --lane c6 --repo-root "$synth" \
  --sw4-confirmed c6 \
  --state-file "${s7}/hf.state" \
  --summary-file "${s7}/hf.json" \
  --ra8-ci "$fake_ra8_ci" --uart-script "$fake_uart" \
  --deployment-file "$deploy_yml" >/dev/null 2>&1
rc=$?
set -e
assert_eq "1" "$rc" "scenario 7a HardFault during C6 probe must exit 1 FAIL"
python3 - "${s7}/hf.json" <<'PY'
import json, sys
from pathlib import Path
s = json.loads(Path(sys.argv[1]).read_text())
assert s["verdict"] == "FAIL", s
assert s["coprocessor_probe"]["status"] == "ERROR", s
PY

rm -f "${synth}/examples/ek_ra8d2/hw_validated/c6/c6_spi_probe/build/c6_spi_probe.elf"
set +e
FAKE_RA8_CI_LOG="${s7}/ra8_miss.log" \
  FAKE_UART_LOG="${s7}/uart_miss.log" \
  "$suite_script" \
  --board ek-ra8d2 --lane c6 --repo-root "$synth" \
  --sw4-confirmed c6 \
  --state-file "${s7}/miss.state" \
  --summary-file "${s7}/miss.json" \
  --ra8-ci "$fake_ra8_ci" --uart-script "$fake_uart" \
  --deployment-file "$deploy_yml" >/dev/null 2>&1
rc=$?
set -e
assert_eq "1" "$rc" "scenario 7b missing probe ELF must exit 1 FAIL, not SKIP"
echo "PASS: scenario 7 (HardFault and missing probe ELF -> FAIL 1, never SKIP)"

# Scenario 8: run_main_hil.sh --lane c6 SW4 mismatch (78) and env absent clean-SKIP (0).
s8="${tmp_dir}/s8"
mkdir -p "$s8"
set +e
FAKE_RA8_CI_LOG="${s8}/ra8_bad.log" \
  RA8_CI_BIN="$fake_ra8_ci" \
  RA8_HIL_PROBE_SCRIPT="$fake_probe" \
  RA8_HIL_UART_SCRIPT="$fake_uart" \
  RA8_HIL_POST_RUN_CHECK="$fake_post_check" \
  RA8_HIL_DEPLOYMENT_FILE="$deploy_yml" \
  "$main_script" \
  --board ek-ra8d2 --lane c6 --repo-root "$synth" \
  --sw4-confirmed default \
  --why "scenario-8-mismatch" >/dev/null 2>&1
rc=$?
set -e
assert_eq "78" "$rc" "scenario 8a run_main_hil.sh SW4 mismatch exit 78"

FAKE_RA8_CI_LOG="${s8}/ra8_skip.log" \
  RA8_CI_BIN="$fake_ra8_ci" \
  RA8_HIL_PROBE_SCRIPT="$fake_probe" \
  RA8_HIL_UART_SCRIPT="$fake_uart" \
  RA8_HIL_POST_RUN_CHECK="$fake_post_check" \
  RA8_HIL_DEPLOYMENT_FILE="$deploy_yml" \
  RA8_HIL_C6_ATTACHED=0 \
  "$main_script" \
  --board ek-ra8d2 --lane c6 --repo-root "$synth" \
  --sw4-confirmed c6 \
  --summary-file "${s8}/skip.json" \
  --why "scenario-8-skip" >/dev/null 2>&1
python3 - "${s8}/skip.json" <<'PY'
import json, sys
from pathlib import Path
s = json.loads(Path(sys.argv[1]).read_text())
assert s["verdict"] == "SKIP" and s["counts"]["skipped"] == 3, s
PY
echo "PASS: scenario 8 (run_main_hil.sh --lane c6 CONFIG_ERROR and clean SKIP)"
