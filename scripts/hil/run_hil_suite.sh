#!/bin/bash -p
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# Cooperative HIL suite runner with SW4 pre-flight guard, C6 clean-SKIP probe,
# atomic progress state, structured run summaries, and yield/resume support.
set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
default_repo_root="$(cd -- "${script_dir}/../.." && pwd -P)"
# shellcheck source=scripts/hil/lib/jlink_common.sh
. "${script_dir}/lib/jlink_common.sh"

usage() {
  cat <<'EOF'
Usage: run_hil_suite.sh --board <id> (--manifest <file> | --lane <name> | --case <spec>...) [options]
  --board <id>                     Target board ID (ek-ra8d2, fpb-ra8e1, fpb-ra4t1)
  --manifest <file>                JSON manifest (hil-manifest.json) or pipe-delimited case list
  --lane <name>                    HIL lane name (default, hil, c6); discovers cases if no --manifest/--case
  --lanes-config <path>            Lane hardware declaration JSON (default: ci/hil-lanes.json)
  --ci-config <path>               CI config JSON used when resolving --lane (default: ci/ci-config.json)
  --repo-root <path>               Repository root (default: inferred from script location)
  --case <spec>                    Repeatable inline case spec (case_id|elf|symbol|min|sec[|fsym|fmax])
  --state-file <path>              Completed case state file (default: .hil-suite-<board>.state)
  --summary-file <path>            Optional JSON run summary output path
  --junit-file <path>              Optional JUnit XML report output path
  --diag-dir <dir>                 Optional directory for per-failed-case SWD diagnostic dumps
  --continue-on-failure            Continue executing remaining cases after a case failure
  --max-failures <N>               Stop after N failed cases (0 = unlimited; default: 1)
  --swd-speed <khz>                Optional SWD clock speed in kHz exported as RA8_HIL_SWD_SPEED_KHZ
  --sw4-confirmed <profile>        Operator confirmation of physical SW4 DIP profile (default, hil, c6)
  --sw4-actual <spec>              Observed SW4 profile or switch list (overrides env/rig file)
  --sw4-probe-cmd <cmd>            Automated SW4 probe command
  --rig-sw4-file <path>            Rig SW4 configuration file (.json or .env)
  --c6-probe-script <path>         Pre-tier ESP32-C6 probe script (default: sibling c6_coprocessor_probe.sh)
  --skip-exit-code <N>             Exit code for clean tier SKIP (default: 0; e.g. 77 for GNU skip)
  --class <human|ci|agent>         Lease priority class (default: ci)
  --lease-duration <dur>           Lease duration per grant (default: manifest lease_duration or 30m)
  --why <reason>                   Lease reason string (default: "hil suite")
  --ra8-ci <bin>                   ra8-ci binary path (default: ${RA8_CI_BIN:-/usr/local/bin/ra8-ci})
  --ra8-probe <bin>                ra8_probe binary override (exported as RA8_PROBE_BIN)
  --probe-script <path>            Memprobe script path (default: sibling jlink_memprobe.sh)
  --uart-script <path>             UART scrape script path (default: sibling uart_scrape.sh)
  --rtt-script <path>              RTT scrape script path (default: sibling rtt_scrape.sh)
  --eth-script <path>              Ethernet wire test script path (default: sibling eth_tcp.sh)
  --camera-script <path>           Camera livestream verifier script (for c6_camera_livestream mode)
  --exit-low-power-script <path>   POR recovery script path (default: sibling exit_low_power.sh)
  --post-run-check <path>          Optional SWD post-run check script run before releasing lease
  --deployment-file <path>         Deployment YAML passed to --post-run-check and SW4 lookup
  -h, --help                       Show this help message
EOF
}

log() {
  printf '[run_hil_suite] %s\n' "$*" >&2
}

require_arg() {
  if [ "$#" -lt 2 ] || [ -z "${2:-}" ]; then
    echo "run_hil_suite.sh: $1 requires a value" >&2
    exit 2
  fi
}

board=""
manifest_file=""
lane_arg=""
repo_root="$default_repo_root"
lanes_config=""
ci_config=""
state_file=""
summary_file=""
junit_file=""
diag_dir="${RA8_HIL_DIAG_DIR:-}"
continue_on_failure="0"
max_failures=""
swd_speed_khz="${RA8_HIL_SWD_SPEED_KHZ:-}"
sw4_confirmed=""
sw4_actual=""
sw4_probe_cmd=""
rig_sw4_file=""
c6_probe_script="${RA8_HIL_C6_PROBE_SCRIPT:-${script_dir}/c6_coprocessor_probe.sh}"
skip_exit_code="0"
lease_class="ci"
lease_duration=""
why="hil suite"
ra8_ci="${RA8_CI_BIN:-/usr/local/bin/ra8-ci}"
ra8_probe_bin="${RA8_PROBE_BIN:-}"
probe_script="${script_dir}/jlink_memprobe.sh"
uart_script="${script_dir}/uart_scrape.sh"
rtt_script="${script_dir}/rtt_scrape.sh"
eth_script="${script_dir}/eth_tcp.sh"
camera_script="${RA8_HIL_CAMERA_SCRIPT:-}"
exit_low_power_script="${script_dir}/exit_low_power.sh"
post_run_check=""
deployment_file="${RA8_HIL_DEPLOYMENT_FILE:-/etc/ra8-ci/deployment.yml}"
lane_guard="${script_dir}/hil_lane_guard.py"
declare -a cli_cases=()

while [ "$#" -gt 0 ]; do
  case "$1" in
    -h | --help)
      usage
      exit 0
      ;;
    --board)
      require_arg "$1" "${2:-}"
      board="$2"
      shift 2
      ;;
    --manifest)
      require_arg "$1" "${2:-}"
      manifest_file="$2"
      shift 2
      ;;
    --lane)
      require_arg "$1" "${2:-}"
      lane_arg="$2"
      shift 2
      ;;
    --lanes-config)
      require_arg "$1" "${2:-}"
      lanes_config="$2"
      shift 2
      ;;
    --ci-config)
      require_arg "$1" "${2:-}"
      ci_config="$2"
      shift 2
      ;;
    --repo-root)
      require_arg "$1" "${2:-}"
      repo_root="$2"
      shift 2
      ;;
    --case)
      require_arg "$1" "${2:-}"
      cli_cases+=("$2")
      shift 2
      ;;
    --state-file)
      require_arg "$1" "${2:-}"
      state_file="$2"
      shift 2
      ;;
    --summary-file)
      require_arg "$1" "${2:-}"
      summary_file="$2"
      shift 2
      ;;
    --junit-file)
      require_arg "$1" "${2:-}"
      junit_file="$2"
      shift 2
      ;;
    --diag-dir)
      require_arg "$1" "${2:-}"
      diag_dir="$2"
      shift 2
      ;;
    --continue-on-failure)
      continue_on_failure="1"
      shift
      ;;
    --max-failures)
      require_arg "$1" "${2:-}"
      max_failures="$2"
      shift 2
      ;;
    --swd-speed)
      require_arg "$1" "${2:-}"
      swd_speed_khz="$2"
      shift 2
      ;;
    --sw4-confirmed)
      require_arg "$1" "${2:-}"
      sw4_confirmed="$2"
      shift 2
      ;;
    --sw4-actual)
      require_arg "$1" "${2:-}"
      sw4_actual="$2"
      shift 2
      ;;
    --sw4-probe-cmd)
      require_arg "$1" "${2:-}"
      sw4_probe_cmd="$2"
      shift 2
      ;;
    --rig-sw4-file)
      require_arg "$1" "${2:-}"
      rig_sw4_file="$2"
      shift 2
      ;;
    --c6-probe-script)
      require_arg "$1" "${2:-}"
      c6_probe_script="$2"
      shift 2
      ;;
    --skip-exit-code)
      require_arg "$1" "${2:-}"
      skip_exit_code="$2"
      shift 2
      ;;
    --class)
      require_arg "$1" "${2:-}"
      lease_class="$2"
      shift 2
      ;;
    --lease-duration)
      require_arg "$1" "${2:-}"
      lease_duration="$2"
      shift 2
      ;;
    --why)
      require_arg "$1" "${2:-}"
      why="$2"
      shift 2
      ;;
    --ra8-ci)
      require_arg "$1" "${2:-}"
      ra8_ci="$2"
      shift 2
      ;;
    --ra8-probe)
      require_arg "$1" "${2:-}"
      ra8_probe_bin="$2"
      shift 2
      ;;
    --probe-script)
      require_arg "$1" "${2:-}"
      probe_script="$2"
      shift 2
      ;;
    --uart-script)
      require_arg "$1" "${2:-}"
      uart_script="$2"
      shift 2
      ;;
    --rtt-script)
      require_arg "$1" "${2:-}"
      rtt_script="$2"
      shift 2
      ;;
    --eth-script)
      require_arg "$1" "${2:-}"
      eth_script="$2"
      shift 2
      ;;
    --camera-script)
      require_arg "$1" "${2:-}"
      camera_script="$2"
      shift 2
      ;;
    --exit-low-power-script)
      require_arg "$1" "${2:-}"
      exit_low_power_script="$2"
      shift 2
      ;;
    --post-run-check)
      require_arg "$1" "${2:-}"
      post_run_check="$2"
      shift 2
      ;;
    --deployment-file)
      require_arg "$1" "${2:-}"
      deployment_file="$2"
      shift 2
      ;;
    *)
      echo "run_hil_suite.sh: unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

case "$board" in
  ek-ra8d2 | fpb-ra8e1 | fpb-ra4t1) ;;
  "")
    echo "run_hil_suite.sh: --board is required" >&2
    usage >&2
    exit 2
    ;;
  *)
    echo "run_hil_suite.sh: unsupported board '$board'" >&2
    exit 2
    ;;
esac

ra8_hil_apply_deployment_env "$deployment_file" "$board"

case "$lease_class" in
  human | ci | agent) ;;
  *)
    echo "run_hil_suite.sh: unsupported --class '$lease_class'" >&2
    exit 2
    ;;
esac

if ! [[ "$skip_exit_code" =~ ^[0-9]+$ ]] || [ "$skip_exit_code" -gt 255 ]; then
  echo "run_hil_suite.sh: invalid --skip-exit-code '$skip_exit_code'" >&2
  exit 2
fi

if [ -n "$max_failures" ]; then
  if ! [[ "$max_failures" =~ ^[0-9]+$ ]]; then
    echo "run_hil_suite.sh: invalid --max-failures '$max_failures'" >&2
    exit 2
  fi
  if [ "$max_failures" -eq 0 ] || [ "$max_failures" -gt 1 ]; then
    continue_on_failure="1"
  fi
elif [ "$continue_on_failure" = "1" ]; then
  max_failures="0"
else
  max_failures="1"
fi

if [ -n "$swd_speed_khz" ]; then
  if ! [[ "$swd_speed_khz" =~ ^[0-9]+$ ]] || [ "$swd_speed_khz" -lt 100 ] || [ "$swd_speed_khz" -gt 50000 ]; then
    echo "run_hil_suite.sh: invalid --swd-speed '$swd_speed_khz'" >&2
    exit 2
  fi
  export RA8_HIL_SWD_SPEED_KHZ="$swd_speed_khz"
fi

if [ -n "$diag_dir" ]; then
  mkdir -p "$diag_dir"
  export RA8_HIL_DIAG_DIR="$diag_dir"
fi

if [ -n "$manifest_file" ] && [ "${#cli_cases[@]}" -gt 0 ]; then
  echo "run_hil_suite.sh: pass --manifest OR --case, not both" >&2
  exit 2
fi

if [ -z "$lanes_config" ]; then
  if [ -f "${repo_root}/ci/hil-lanes.json" ]; then
    lanes_config="${repo_root}/ci/hil-lanes.json"
  else
    lanes_config="${default_repo_root}/ci/hil-lanes.json"
  fi
fi

if [ -z "$ci_config" ]; then
  if [ -f "${repo_root}/ci/ci-config.json" ]; then
    ci_config="${repo_root}/ci/ci-config.json"
  else
    ci_config="${default_repo_root}/ci/ci-config.json"
  fi
fi

if [ ! -x "$ra8_ci" ] && ! command -v "$ra8_ci" >/dev/null 2>&1; then
  echo "run_hil_suite.sh: ra8-ci executable not found: $ra8_ci" >&2
  exit 2
fi

if [ -n "$ra8_probe_bin" ]; then
  if [ ! -x "$ra8_probe_bin" ] && ! command -v "$ra8_probe_bin" >/dev/null 2>&1; then
    echo "run_hil_suite.sh: ra8_probe executable not found: $ra8_probe_bin" >&2
    exit 2
  fi
  export RA8_PROBE_BIN="$ra8_probe_bin"
fi

if [ -n "$post_run_check" ] && [ ! -x "$post_run_check" ]; then
  echo "run_hil_suite.sh: post-run check script not executable: $post_run_check" >&2
  exit 2
fi

if [ -z "$state_file" ]; then
  state_file=".hil-suite-${board}.state"
fi

tmp_work_dir="$(mktemp -d "${TMPDIR:-/tmp}/ra8_hil_suite.XXXXXX")"
cases_verdict_file="${tmp_work_dir}/cases.tsv"
cases_junit_file="${tmp_work_dir}/cases_junit.tsv"
: >"$cases_verdict_file"
: >"$cases_junit_file"

now_sec() {
  if [ -n "${EPOCHREALTIME:-}" ]; then
    printf '%s\n' "$EPOCHREALTIME"
  else
    date +%s
  fi
}

elapsed_sec() {
  awk -v s="$1" -v e="$2" 'BEGIN { d = e - s; if (d < 0) d = 0; printf "%.3f\n", d }'
}

sanitize_case_filename() {
  printf '%s' "$1" | tr '/: ' '___' | tr -cd 'A-Za-z0-9._-'
}

leased=0
# shellcheck disable=SC2329  # invoked via EXIT trap
cleanup() {
  local rc=$?
  trap - EXIT INT TERM
  if [ "$leased" -eq 1 ]; then
    leased=0
    log "releasing board lease: $board"
    "$ra8_ci" board free "$board" >/dev/null 2>&1 || true
  fi
  rm -rf "${tmp_work_dir:-}"
  exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

if [ -z "$manifest_file" ] && [ "${#cli_cases[@]}" -eq 0 ] && [ -n "$lane_arg" ]; then
  manifest_file="${tmp_work_dir}/resolved-lane-manifest.json"
  python3 "${default_repo_root}/ci/validate_ci_config.py" \
    --config "$ci_config" \
    --repo-root "$repo_root" \
    --lanes-config "$lanes_config" \
    resolve-hil --board "$board" --lane "$lane_arg" >"$manifest_file" || exit 2
fi

declare -a normalized_cases=()
declare -a all_case_ids=()
uses_memprobe=0
uses_uart_scrape=0
uses_rtt_scrape=0
uses_eth_tcp=0
uses_post_por=0
manifest_lease_duration=""
manifest_lane=""
manifest_uart_device=""
manifest_uart_baud="115200"
recovery_elf=""
coproc_device=""
coproc_probe_case=""
coproc_probe_elf=""
coproc_expect=""
coproc_absent_pattern=""
coproc_timeout="45"

is_json_manifest() {
  python3 - "$1" <<'PY'
import sys
from pathlib import Path
text = Path(sys.argv[1]).read_text(encoding="utf-8", errors="replace").lstrip()
sys.exit(0 if text.startswith("{") else 1)
PY
}

if [ -n "$manifest_file" ]; then
  if [ ! -f "$manifest_file" ]; then
    echo "run_hil_suite.sh: manifest file not found: $manifest_file" >&2
    exit 2
  fi
  if is_json_manifest "$manifest_file"; then
    manifest_dir="$(cd -- "$(dirname -- "$manifest_file")" && pwd -P)"
    parsed_meta="$(python3 - "$manifest_file" "$board" "$manifest_dir" "$repo_root" <<'PY'
import json
import re
import sys
from pathlib import Path

manifest_path = Path(sys.argv[1])
expected_board = sys.argv[2]
manifest_dir = Path(sys.argv[3])
repo_root = Path(sys.argv[4])
CANONICAL_PATH_RE = re.compile(r"^[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)+$")

def resolve_artifact_path(raw: str) -> str:
    if not raw:
        return ""
    p = Path(raw)
    if p.is_absolute() or p.exists():
        return raw
    for base in (manifest_dir, repo_root):
        cand = base / raw
        if cand.exists():
            return str(cand)
    return raw

try:
    data = json.loads(manifest_path.read_text(encoding="utf-8"))
except (OSError, json.JSONDecodeError) as exc:
    print(f"run_hil_suite.sh: invalid JSON manifest: {exc}", file=sys.stderr)
    sys.exit(2)

if data.get("board") and data["board"] != expected_board:
    print(
        f"run_hil_suite.sh: manifest board '{data['board']}' != '{expected_board}'",
        file=sys.stderr,
    )
    sys.exit(2)

cases = data.get("cases")
if not isinstance(cases, list) or not cases:
    print("run_hil_suite.sh: JSON manifest has no cases", file=sys.stderr)
    sys.exit(2)

default_uart = str(data.get("uart_device") or "")
default_baud = str(data.get("uart_baud") or 115200)
seen_ids = set()
print(f"LEASE\x1f{str(data.get('lease_duration') or '')}")
print(f"LANE\x1f{str(data.get('lane') or '')}")
print(f"UART_META\x1f{default_uart}\x1f{default_baud}")

rec_elf = resolve_artifact_path(str(data.get("recovery_elf") or ""))
if rec_elf:
    print(f"RECOVERY\x1f{rec_elf}")

coproc = data.get("coprocessor_probe")
if isinstance(coproc, dict):
    c_dev = str(coproc.get("device") or "")
    c_case = str(coproc.get("probe_case_id") or "")
    c_elf = resolve_artifact_path(str(coproc.get("probe_elf") or ""))
    c_expect = str(coproc.get("present_banner") or "")
    c_absent = str(coproc.get("absent_banner_pattern") or "")
    print(f"COPROC\x1f{c_dev}\x1f{c_case}\x1f{c_elf}\x1f{c_expect}\x1f{c_absent}")

for c in cases:
    if not isinstance(c, dict):
        print("run_hil_suite.sh: invalid case object in manifest", file=sys.stderr)
        sys.exit(2)
    cid = c.get("id", "")
    if not isinstance(cid, str) or "/" not in cid or not CANONICAL_PATH_RE.match(cid):
        print(
            f"run_hil_suite.sh: case id '{cid}' must be a canonical repo-relative path",
            file=sys.stderr,
        )
        sys.exit(2)
    if cid in seen_ids:
        print(f"run_hil_suite.sh: duplicate case id '{cid}' in manifest", file=sys.stderr)
        sys.exit(2)
    seen_ids.add(cid)

    mode = str(c.get("mode") or "jlink_memprobe")
    elf = resolve_artifact_path(str(c.get("elf") or ""))
    if mode != "c6_camera_livestream" and not elf:
        print(f"run_hil_suite.sh: case '{cid}' missing elf path", file=sys.stderr)
        sys.exit(2)

    post_por = "1" if c.get("post_power_cycle_halt") else "0"
    if mode == "jlink_memprobe":
        sym = str(c.get("symbol") or "")
        min_adv = str(c.get("min_advance") if c.get("min_advance") is not None else 5)
        secs = str(c.get("seconds") if c.get("seconds") is not None else 3)
        fsym = str(c.get("failure_symbol") or "")
        fmax = str(c.get("max_failure_advance") if c.get("max_failure_advance") is not None else "")
        if not sym:
            print(f"run_hil_suite.sh: case '{cid}' missing symbol", file=sys.stderr)
            sys.exit(2)
        fields = [mode, post_por, cid, elf, sym, min_adv, secs, fsym, fmax, ""]
    elif mode == "uart_scrape":
        expect = str(c.get("expect") or "")
        expect_neg = str(c.get("expect_negative") or "")
        timeout_s = str(c.get("timeout_s") if c.get("timeout_s") is not None else 10)
        baud = str(c.get("baud") if c.get("baud") is not None else default_baud)
        serial_dev = str(c.get("serial_device") or default_uart)
        short_ok = "1" if c.get("expect_short_ok") else "0"
        prov_wifi = "1" if c.get("provision_wifi") else "0"
        if not expect:
            print(f"run_hil_suite.sh: case '{cid}' missing expect", file=sys.stderr)
            sys.exit(2)
        fields = [mode, post_por, cid, elf, expect, expect_neg, timeout_s, baud, serial_dev, short_ok, prov_wifi]
    elif mode == "rtt_scrape":
        expect = str(c.get("expect") or "")
        expect_neg = str(c.get("expect_negative") or "")
        buf_sym = str(c.get("rtt_buf_symbol") or "s_rtt_up_buf")
        buf_bytes = str(c.get("rtt_buf_bytes") if c.get("rtt_buf_bytes") is not None else 128)
        timeout_s = str(c.get("timeout_s") if c.get("timeout_s") is not None else 10)
        short_ok = "1" if c.get("expect_short_ok") else "0"
        if not expect:
            print(f"run_hil_suite.sh: case '{cid}' missing expect", file=sys.stderr)
            sys.exit(2)
        fields = [mode, post_por, cid, elf, expect, expect_neg, buf_sym, buf_bytes, timeout_s, short_ok, ""]
    elif mode == "hil_eth_tcp":
        board_ip = str(c.get("board_ip") or "")
        port = str(c.get("port") if c.get("port") is not None else 7)
        proto = str(c.get("proto") or "tcp")
        payload_bytes = str(c.get("payload_bytes") if c.get("payload_bytes") is not None else 256)
        boot_tmo = str(c.get("boot_timeout_s") if c.get("boot_timeout_s") is not None else 25)
        probe_tmo = str(c.get("probe_timeout_s") if c.get("probe_timeout_s") is not None else 15)
        if not board_ip:
            print(f"run_hil_suite.sh: case '{cid}' missing board_ip", file=sys.stderr)
            sys.exit(2)
        fields = [mode, post_por, cid, elf, board_ip, port, proto, payload_bytes, boot_tmo, probe_tmo, ""]
    elif mode == "c6_camera_livestream":
        width = str(c.get("frame_width") if c.get("frame_width") is not None else 320)
        height = str(c.get("frame_height") if c.get("frame_height") is not None else 240)
        self_build = "1" if c.get("self_build") else "0"
        fields = [mode, post_por, cid, elf, width, height, self_build, "", "", "", ""]
    else:
        print(f"run_hil_suite.sh: unsupported mode '{mode}' in case '{cid}'", file=sys.stderr)
        sys.exit(2)

    if any("\x1f" in f or "\n" in f for f in fields):
        print(f"run_hil_suite.sh: invalid control character in case '{cid}'", file=sys.stderr)
        sys.exit(2)
    print("CASE\x1f" + "\x1f".join(fields))
PY
)"
    while IFS= read -r row; do
      if [[ "$row" == LEASE$'\x1f'* ]]; then
        manifest_lease_duration="${row#LEASE$'\x1f'}"
      elif [[ "$row" == LANE$'\x1f'* ]]; then
        manifest_lane="${row#LANE$'\x1f'}"
      elif [[ "$row" == UART_META$'\x1f'* ]]; then
        IFS=$'\x1f' read -r _tag manifest_uart_device manifest_uart_baud <<<"$row"
      elif [[ "$row" == RECOVERY$'\x1f'* ]]; then
        recovery_elf="${row#RECOVERY$'\x1f'}"
      elif [[ "$row" == COPROC$'\x1f'* ]]; then
        IFS=$'\x1f' read -r _tag coproc_device coproc_probe_case coproc_probe_elf coproc_expect coproc_absent_pattern <<<"$row"
      elif [[ "$row" == CASE$'\x1f'* ]]; then
        payload="${row#CASE$'\x1f'}"
        case "$payload" in
          jlink_memprobe$'\x1f'*) uses_memprobe=1 ;;
          uart_scrape$'\x1f'*) uses_uart_scrape=1 ;;
          rtt_scrape$'\x1f'*) uses_rtt_scrape=1 ;;
          hil_eth_tcp$'\x1f'*) uses_eth_tcp=1 ;;
        esac
        IFS=$'\x1f' read -r _cm _cp cid _rest <<<"$payload"
        if [ "$_cp" = "1" ]; then
          uses_post_por=1
        fi
        all_case_ids+=("$cid")
        normalized_cases+=("$payload")
      fi
    done <<<"$parsed_meta"
  else
    while IFS= read -r raw_line || [ -n "$raw_line" ]; do
      raw_line="${raw_line%$'\r'}"
      [[ "$raw_line" =~ ^[[:space:]]*$ ]] && continue
      [[ "$raw_line" =~ ^[[:space:]]*# ]] && continue
      cli_cases+=("$raw_line")
    done <"$manifest_file"
  fi
fi

validate_legacy_case_spec() {
  local spec="$1"
  local case_id elf_path symbol min_advance seconds failure_symbol max_failure_advance extra
  IFS='|' read -r case_id elf_path symbol min_advance seconds failure_symbol max_failure_advance extra <<<"$spec"
  if [ -n "$extra" ] || [ -z "$case_id" ] || [ -z "$elf_path" ] || [ -z "$symbol" ] || [ -z "$min_advance" ] || [ -z "$seconds" ]; then
    echo "run_hil_suite.sh: invalid case spec: $spec" >&2
    exit 2
  fi
  if [ -z "$failure_symbol" ] && [ -n "$max_failure_advance" ]; then
    echo "run_hil_suite.sh: max_failure_advance requires failure_symbol in spec: $spec" >&2
    exit 2
  fi
  uses_memprobe=1
  all_case_ids+=("$case_id")
  normalized_cases+=("jlink_memprobe"$'\x1f'"0"$'\x1f'"$case_id"$'\x1f'"$elf_path"$'\x1f'"$symbol"$'\x1f'"$min_advance"$'\x1f'"$seconds"$'\x1f'"$failure_symbol"$'\x1f'"$max_failure_advance"$'\x1f'"")
}

for spec in "${cli_cases[@]}"; do
  validate_legacy_case_spec "$spec"
done

if [ "${#normalized_cases[@]}" -eq 0 ]; then
  echo "run_hil_suite.sh: at least one case via --manifest, --lane, or --case is required" >&2
  exit 2
fi

if [ -z "$lease_duration" ]; then
  lease_duration="${manifest_lease_duration:-30m}"
fi

effective_lane="${lane_arg:-$manifest_lane}"
lane_resolve_args=(--config "$lanes_config" --repo-root "$repo_root" resolve-lane --board "$board")
if [ -n "$effective_lane" ]; then
  lane_resolve_args+=(--lane "$effective_lane")
else
  for cid in "${all_case_ids[@]}"; do
    lane_resolve_args+=(--case-id "$cid")
  done
fi
lane_meta_json="$(python3 "$lane_guard" "${lane_resolve_args[@]}")" || exit 2
resolved_lane=""
lane_coproc_device=""
lane_coproc_case=""
lane_coproc_expect=""
lane_coproc_absent=""
IFS=$'\x1f' read -r resolved_lane lane_coproc_device lane_coproc_case lane_coproc_expect lane_coproc_absent < <(
  python3 - "$lane_meta_json" <<'PY'
import json, sys
meta = json.loads(sys.argv[1])
coproc = meta.get("coprocessor_probe") if isinstance(meta.get("coprocessor_probe"), dict) else {}
fields = [
    str(meta.get("lane") or ""),
    str(coproc.get("device") or ""),
    str(coproc.get("probe_case_id") or ""),
    str(coproc.get("present_banner") or ""),
    str(coproc.get("absent_banner_pattern") or ""),
]
print("\x1f".join(fields))
PY
)

[ -n "$coproc_device" ] || coproc_device="$lane_coproc_device"
[ -n "$coproc_probe_case" ] || coproc_probe_case="$lane_coproc_case"
[ -n "$coproc_expect" ] || coproc_expect="$lane_coproc_expect"
[ -n "$coproc_absent_pattern" ] || coproc_absent_pattern="$lane_coproc_absent"

if [ -n "$coproc_device" ] && [ -z "$coproc_probe_elf" ] && [ -n "$coproc_probe_case" ]; then
  for row in "${normalized_cases[@]}"; do
    IFS=$'\x1f' read -r _rm _rp rcid relf _rrest <<<"$row"
    if [ "$rcid" = "$coproc_probe_case" ] && [ -n "$relf" ]; then
      coproc_probe_elf="$relf"
      break
    fi
  done
  if [ -z "$coproc_probe_elf" ]; then
    probe_app_name="${coproc_probe_case##*/}"
    if [ -f "${repo_root}/zig-out/arm/${probe_app_name}.elf" ]; then coproc_probe_elf="${repo_root}/zig-out/arm/${probe_app_name}.elf"; else coproc_probe_elf="${repo_root}/${coproc_probe_case}/build/${probe_app_name}.elf"; fi
  fi
fi

write_junit_if_requested() {
  local verdict="$1" skip_reason="${2:-}"
  if [ -z "$junit_file" ] && [ -z "${GITHUB_STEP_SUMMARY:-}" ]; then
    return 0
  fi
  python3 - "$junit_file" "$board" "$resolved_lane" "$verdict" "$skip_reason" "$cases_junit_file" "${GITHUB_STEP_SUMMARY:-}" <<'PY' || true
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

junit_path_str, board, lane, verdict, skip_reason, tsv_path_str, gh_summary_str = sys.argv[1:8]
rows = []
tsv_path = Path(tsv_path_str)
if tsv_path.is_file():
    for raw in tsv_path.read_text(encoding="utf-8", errors="replace").splitlines():
        if not raw.strip():
            continue
        parts = raw.split("\t")
        while len(parts) < 5:
            parts.append("")
        rows.append(parts[:5])

total = len(rows)
passed = sum(1 for r in rows if r[1] == "PASS")
failed = sum(1 for r in rows if r[1] == "FAIL")
skipped = sum(1 for r in rows if r[1] == "SKIP")
total_time = sum(float(r[2]) if r[2] else 0.0 for r in rows)

if junit_path_str:
    junit_path = Path(junit_path_str)
    junit_path.parent.mkdir(parents=True, exist_ok=True)
    testsuites = ET.Element("testsuites")
    suite = ET.SubElement(
        testsuites,
        "testsuite",
        name=f"hil-{board}-{lane}",
        tests=str(total if total > 0 else 1),
        failures=str(failed if total > 0 else (1 if verdict in ("FAIL", "CONFIG_ERROR") else 0)),
        skipped=str(skipped),
        time=f"{total_time:.3f}",
    )
    classname = f"hil.{board}.{lane}"
    if rows:
        for cid, cv, dur, reason, diag_file in rows:
            tc = ET.SubElement(
                suite,
                "testcase",
                classname=classname,
                name=cid,
                time=dur or "0.000",
            )
            if cv == "FAIL":
                fail_el = ET.SubElement(tc, "failure", message=reason or "HIL case failed")
                diag_text = ""
                if diag_file and Path(diag_file).is_file():
                    diag_text = Path(diag_file).read_text(encoding="utf-8", errors="replace")
                fail_el.text = diag_text or reason or "HIL case failed"
            elif cv == "SKIP":
                ET.SubElement(tc, "skipped", message=reason or skip_reason or "skipped")
    else:
        tc = ET.SubElement(suite, "testcase", classname=classname, name=f"preflight-{verdict.lower()}", time="0.000")
        if verdict in ("FAIL", "CONFIG_ERROR"):
            fail_el = ET.SubElement(tc, "failure", message=skip_reason or verdict)
            fail_el.text = skip_reason or verdict
        elif verdict == "SKIP":
            ET.SubElement(tc, "skipped", message=skip_reason or "skipped")

    tree = ET.ElementTree(testsuites)
    ET.indent(tree, space="  ")
    tmp_out = junit_path.with_suffix(junit_path.suffix + ".tmp")
    tree.write(tmp_out, encoding="utf-8", xml_declaration=True)
    tmp_out.replace(junit_path)

if gh_summary_str:
    gh_path = Path(gh_summary_str)
    lines = [
        f"### HIL Suite `{board}` (`{lane}`): **{verdict}**",
        "",
        "| Total | Passed | Failed | Skipped | Time |",
        "| ---: | ---: | ---: | ---: | ---: |",
        f"| {total} | {passed} | {failed} | {skipped} | {total_time:.1f}s |",
        "",
    ]
    failed_rows = [r for r in rows if r[1] == "FAIL"]
    if failed_rows:
        lines.append("**Failed cases:**")
        for cid, _cv, dur, reason, _df in failed_rows:
            lines.append(f"- `{cid}` ({dur or '0.000'}s): {reason or 'failed'}")
        lines.append("")
    with gh_path.open("a", encoding="utf-8") as fh:
        fh.write("\n".join(lines) + "\n")
PY
}

capture_suite_swd_diag() {
  local case_id="$1" out_file="${2:-}"
  if [ "${RA8_HIL_CAPTURE_DIAG_ON_FAIL:-1}" = "0" ]; then
    return 0
  fi
  local probe_target="" probe_serial=""
  probe_target="$(ra8_hil_probe_target "$board" 2>/dev/null || true)"
  probe_serial="$(ra8_hil_default_serial "$board" 2>/dev/null || true)"
  if [ -z "$probe_target" ] || [ -z "$probe_serial" ]; then
    return 0
  fi
  if ! ra8_hil_probe_bin >/dev/null 2>&1; then
    return 0
  fi

  local diag_tmp=""
  diag_tmp="${tmp_work_dir}/swd_diag_$(sanitize_case_filename "$case_id")"
  mkdir -p "$diag_tmp"
  local fd_log="${diag_tmp}/fault_dump.log"
  local info_log="${diag_tmp}/info.log"
  local scb_log="${diag_tmp}/scb.log"
  local dhcsr_log="${diag_tmp}/dhcsr.log"
  local diag_json="${diag_tmp}/diag.json"
  local fd_rc=0

  ra8_hil_run_probe 10 "$fd_log" fault-dump --target "$probe_target" --serial "$probe_serial" --core all --resume --json || fd_rc=$?
  if [ "$fd_rc" -eq 0 ] && [ -s "$fd_log" ] && python3 -c 'import json, sys; json.load(open(sys.argv[1]))' "$fd_log" >/dev/null 2>&1; then
    cp -f "$fd_log" "$diag_json"
    printf -- '--- SWD fault-dump (%s, %s) ---\n' "$board" "$case_id" >&2
    cat "$diag_json" >&2
    printf -- '\n--- end SWD fault-dump ---\n' >&2
  else
    local info_rc=0 scb_rc=0 dhcsr_rc=0
    ra8_hil_run_probe 10 "$info_log" info --target "$probe_target" --serial "$probe_serial" --json || info_rc=$?
    ra8_hil_run_probe 10 "$scb_log" memprobe read32 0xE000ED24 7 --target "$probe_target" --serial "$probe_serial" --json || scb_rc=$?
    ra8_hil_run_probe 10 "$dhcsr_log" memprobe read32 0xE000EDF0 1 --target "$probe_target" --serial "$probe_serial" --json || dhcsr_rc=$?

    python3 - "$board" "$probe_target" "$probe_serial" "$case_id" "$info_log" "$info_rc" "$scb_log" "$scb_rc" "$dhcsr_log" "$dhcsr_rc" "$diag_json" <<'PY' >&2 || true
import json
import sys
from pathlib import Path

board, target, serial, case_id = sys.argv[1:5]
info_path, info_rc = Path(sys.argv[5]), int(sys.argv[6])
scb_path, scb_rc = Path(sys.argv[7]), int(sys.argv[8])
dhcsr_path, dhcsr_rc = Path(sys.argv[9]), int(sys.argv[10])
out_path = Path(sys.argv[11])

def read_json_or_raw(p: Path):
    if not p.is_file():
        return None
    raw = p.read_text(encoding="utf-8", errors="replace").strip()
    if not raw:
        return None
    try:
        return json.loads(raw)
    except json.JSONDecodeError:
        return {"raw": raw}

def extract_words(obj):
    if isinstance(obj, dict):
        for k in ("words", "values", "data"):
            val = obj.get(k)
            if isinstance(val, list):
                return val
        if "value" in obj and isinstance(obj["value"], int):
            return [obj["value"]]
    return []

info_obj = read_json_or_raw(info_path)
scb_obj = read_json_or_raw(scb_path)
dhcsr_obj = read_json_or_raw(dhcsr_path)

scb_names = ["SHCSR", "CFSR", "HFSR", "DFSR", "MMFAR", "BFAR", "AFSR"]
scb_words = extract_words(scb_obj)
scb_regs = {}
for idx, name in enumerate(scb_names):
    if idx < len(scb_words):
        w = scb_words[idx]
        scb_regs[name] = f"0x{w:08X}" if isinstance(w, int) else str(w)

dhcsr_words = extract_words(dhcsr_obj)
dhcsr_val = None
if dhcsr_words:
    w0 = dhcsr_words[0]
    dhcsr_val = f"0x{w0:08X}" if isinstance(w0, int) else str(w0)

payload = {
    "source": "ra8_probe_info_memprobe",
    "board": board,
    "target": target,
    "serial": serial,
    "case_id": case_id,
    "info_rc": info_rc,
    "info": info_obj,
    "scb_rc": scb_rc,
    "scb_fault_regs": scb_regs,
    "dhcsr_rc": dhcsr_rc,
    "dhcsr": dhcsr_val,
}
if not scb_regs and scb_obj is not None:
    payload["scb_raw"] = scb_obj
if dhcsr_val is None and dhcsr_obj is not None:
    payload["dhcsr_raw"] = dhcsr_obj

rendered = json.dumps(payload, indent=2)
out_path.write_text(rendered + "\n", encoding="utf-8")

print(f"--- SWD failure diagnostics ({board}, {case_id}) ---")
if scb_regs or dhcsr_val:
    summary_parts = []
    if dhcsr_val:
        summary_parts.append(f"DHCSR={dhcsr_val}")
    for k in ("CFSR", "HFSR", "DFSR", "MMFAR", "BFAR", "SHCSR", "AFSR"):
        if k in scb_regs:
            summary_parts.append(f"{k}={scb_regs[k]}")
    print("[swd-diag] " + " ".join(summary_parts))
print(rendered)
print("--- end SWD failure diagnostics ---")
PY
  fi

  if [ -n "$out_file" ] && [ -f "$diag_json" ]; then
    mkdir -p "$(dirname -- "$out_file")"
    cp -f "$diag_json" "$out_file"
  fi
}

write_summary_if_requested() {
  local verdict="$1" exit_code="$2" skip_reason="${3:-}" coproc_json="${4:-}"
  if [ -n "$summary_file" ]; then
    local -a sum_args=(
      --config "$lanes_config"
      --repo-root "$repo_root"
      write-summary
      --output "$summary_file"
      --verdict "$verdict"
      --exit-code "$exit_code"
      --board "$board"
      --lane "$resolved_lane"
      --cases-file "$cases_verdict_file"
    )
    [ -n "${sw4_result_json:-}" ] && sum_args+=(--sw4-json "$sw4_result_json")
    [ -n "$coproc_json" ] && sum_args+=(--coprocessor-json "$coproc_json")
    [ -n "$skip_reason" ] && sum_args+=(--skip-reason "$skip_reason")
    python3 "$lane_guard" "${sum_args[@]}"
  fi
  write_junit_if_requested "$verdict" "$skip_reason"
}

# ---- Pre-flight SW4 DIP switch verification (BEFORE lease or flashing) ------
sw4_args=(--config "$lanes_config" --repo-root "$repo_root" check-sw4 --board "$board" --lane "$resolved_lane")
[ -n "$sw4_confirmed" ] && sw4_args+=(--sw4-confirmed "$sw4_confirmed")
[ -n "$sw4_actual" ] && sw4_args+=(--sw4-actual "$sw4_actual")
[ -n "$sw4_probe_cmd" ] && sw4_args+=(--sw4-probe-cmd "$sw4_probe_cmd")
[ -n "$rig_sw4_file" ] && sw4_args+=(--rig-sw4-file "$rig_sw4_file")
[ -n "$deployment_file" ] && [ -f "$deployment_file" ] && sw4_args+=(--deployment-file "$deployment_file")

sw4_rc=0
sw4_result_json="$(python3 "$lane_guard" "${sw4_args[@]}")" || sw4_rc=$?

if [ "$sw4_rc" -eq 78 ]; then
  printf 'HIL_SUMMARY verdict=CONFIG_ERROR exit_code=78 board=%s lane=%s passed=0 failed=0 skipped=0 total=%d\n' \
    "$board" "$resolved_lane" "${#normalized_cases[@]}"
  write_summary_if_requested "CONFIG_ERROR" 78 "" ""
  exit 78
elif [ "$sw4_rc" -ne 0 ]; then
  exit "$sw4_rc"
fi

log "SW4 check passed: $(python3 -c 'import json, sys; d = json.loads(sys.argv[1]); print(d.get("reason", ""))' "$sw4_result_json")"

[ "$uses_memprobe" -eq 0 ] || [ -x "$probe_script" ] || {
  echo "run_hil_suite.sh: probe script not executable: $probe_script" >&2
  exit 2
}
[ "$uses_uart_scrape" -eq 0 ] || [ -x "$uart_script" ] || {
  echo "run_hil_suite.sh: uart script not executable: $uart_script" >&2
  exit 2
}
[ "$uses_rtt_scrape" -eq 0 ] || [ -x "$rtt_script" ] || {
  echo "run_hil_suite.sh: rtt script not executable: $rtt_script" >&2
  exit 2
}
[ "$uses_eth_tcp" -eq 0 ] || [ -x "$eth_script" ] || {
  echo "run_hil_suite.sh: eth script not executable: $eth_script" >&2
  exit 2
}
if [ "$uses_post_por" -eq 1 ]; then
  [ -x "$exit_low_power_script" ] || {
    echo "run_hil_suite.sh: exit-low-power script not executable: $exit_low_power_script" >&2
    exit 2
  }
  [ -n "$recovery_elf" ] && [ -f "$recovery_elf" ] || {
    echo "run_hil_suite.sh: recovery_elf missing for post_power_cycle_halt: '$recovery_elf'" >&2
    exit 2
  }
fi

is_case_completed() {
  local case_id="$1"
  [ -f "$state_file" ] && grep -Fxq -- "$case_id" "$state_file"
}

record_passed_case() {
  local case_id="$1"
  local state_dir tmp_state
  state_dir="$(dirname -- "$state_file")"
  mkdir -p "$state_dir"
  tmp_state="$(mktemp "${state_file}.tmp.XXXXXX")"
  if [ -f "$state_file" ]; then
    cat "$state_file" >"$tmp_state"
  fi
  printf '%s\n' "$case_id" >>"$tmp_state"
  mv -f "$tmp_state" "$state_file"
}

is_yield_requested() {
  local json="$1"
  if command -v jq >/dev/null 2>&1; then
    jq -e '(.Phase // .phase) == "yield_requested" or .yield_requested == true' >/dev/null 2>&1 <<<"$json"
    return $?
  fi
  python3 -c 'import json, sys; d = json.load(sys.stdin); sys.exit(0 if (d.get("Phase") == "yield_requested" or d.get("phase") == "yield_requested" or d.get("yield_requested") is True) else 1)' >/dev/null 2>&1 <<<"$json"
}

acquire_lease() {
  log "acquiring $lease_class lease on $board ($lease_duration)"
  "$ra8_ci" board take "$board" --class "$lease_class" --why "$why" --duration "$lease_duration" >/dev/null
  leased=1
}

release_lease() {
  if [ "$leased" -eq 1 ]; then
    leased=0
    log "releasing board lease: $board"
    "$ra8_ci" board free "$board" >/dev/null
  fi
}

pending=0
for row in "${normalized_cases[@]}"; do
  IFS=$'\x1f' read -r _f1 _f2 case_id _rest <<<"$row"
  if ! is_case_completed "$case_id"; then
    pending=$((pending + 1))
  fi
done

if [ "$pending" -eq 0 ]; then
  for cid in "${all_case_ids[@]}"; do
    printf '%s\tPASS\tresumed_from_state\n' "$cid" >>"$cases_verdict_file"
    printf '%s\tPASS\t0.000\tresumed_from_state\t\n' "$cid" >>"$cases_junit_file"
  done
  log "all ${#normalized_cases[@]} cases already completed in $state_file"
  printf 'HIL_SUMMARY verdict=PASS exit_code=0 board=%s lane=%s passed=%d failed=0 skipped=0 total=%d\n' \
    "$board" "$resolved_lane" "${#normalized_cases[@]}" "${#normalized_cases[@]}"
  write_summary_if_requested "PASS" 0 "" ""
  exit 0
fi

acquire_lease

make_coproc_json() {
  python3 - "$1" "$2" "$3" "$4" <<'PY'
import json, sys
print(json.dumps({"device": sys.argv[1], "probe_case_id": sys.argv[2], "status": sys.argv[3], "detail": sys.argv[4]}))
PY
}

coproc_summary_json=""
if [ -n "$coproc_device" ]; then
  if [ ! -x "$c6_probe_script" ]; then
    echo "run_hil_suite.sh: co-processor probe script not executable: $c6_probe_script" >&2
    exit 1
  fi
  coproc_args=(
    --board "$board"
    --lane "$resolved_lane"
    --probe-case "$coproc_probe_case"
    --uart-script "$uart_script"
    --baud "$manifest_uart_baud"
    --timeout "$coproc_timeout"
  )
  [ -n "$coproc_probe_elf" ] && coproc_args+=(--probe-elf "$coproc_probe_elf")
  [ -n "$manifest_uart_device" ] && coproc_args+=(--serial-dev "$manifest_uart_device")
  [ -n "$coproc_expect" ] && coproc_args+=(--expect "$coproc_expect")
  [ -n "$coproc_absent_pattern" ] && coproc_args+=(--absent-pattern "$coproc_absent_pattern")

  log "probing optional co-processor ($coproc_device) before tier"
  coproc_rc=0
  coproc_out="$("$c6_probe_script" "${coproc_args[@]}")" || coproc_rc=$?
  coproc_detail="$(printf '%s\n' "$coproc_out" | tail -n 1)"

  if [ "$coproc_rc" -eq 77 ]; then
    skip_reason="${coproc_device}_coprocessor_absent"
    coproc_summary_json="$(make_coproc_json "$coproc_device" "$coproc_probe_case" "ABSENT" "$coproc_detail")"
    log "co-processor $coproc_device absent; emitting clean SKIP for all ${#all_case_ids[@]} discovered cases"
    for cid in "${all_case_ids[@]}"; do
      printf 'HIL_CASE_VERDICT id=%s verdict=SKIP reason=%s\n' "$cid" "$skip_reason"
      printf '%s\tSKIP\t%s\n' "$cid" "$skip_reason" >>"$cases_verdict_file"
      printf '%s\tSKIP\t0.000\t%s\t\n' "$cid" "$skip_reason" >>"$cases_junit_file"
    done
    release_lease
    printf 'HIL_SUMMARY verdict=SKIP exit_code=%d board=%s lane=%s passed=0 failed=0 skipped=%d total=%d reason=%s\n' \
      "$skip_exit_code" "$board" "$resolved_lane" "${#all_case_ids[@]}" "${#all_case_ids[@]}" "$skip_reason"
    write_summary_if_requested "SKIP" "$skip_exit_code" "$skip_reason" "$coproc_summary_json"
    exit "$skip_exit_code"
  elif [ "$coproc_rc" -eq 78 ]; then
    coproc_summary_json="$(make_coproc_json "$coproc_device" "$coproc_probe_case" "CONFIG_ERROR" "$coproc_detail")"
    release_lease
    printf 'HIL_SUMMARY verdict=CONFIG_ERROR exit_code=78 board=%s lane=%s passed=0 failed=0 skipped=0 total=%d\n' \
      "$board" "$resolved_lane" "${#all_case_ids[@]}"
    write_summary_if_requested "CONFIG_ERROR" 78 "" "$coproc_summary_json"
    exit 78
  elif [ "$coproc_rc" -ne 0 ]; then
    coproc_summary_json="$(make_coproc_json "$coproc_device" "$coproc_probe_case" "ERROR" "$coproc_detail")"
    release_lease
    printf 'HIL_SUMMARY verdict=FAIL exit_code=1 board=%s lane=%s passed=0 failed=1 skipped=0 total=%d reason=coprocessor_probe_error\n' \
      "$board" "$resolved_lane" "${#all_case_ids[@]}"
    write_summary_if_requested "FAIL" 1 "" "$coproc_summary_json"
    exit 1
  fi

  coproc_summary_json="$(make_coproc_json "$coproc_device" "$coproc_probe_case" "PRESENT" "$coproc_detail")"
  log "co-processor $coproc_device present; running tier"
fi

passed_count=0
failed_count=0
for row in "${normalized_cases[@]}"; do
  IFS=$'\x1f' read -r mode post_por case_id f4 f5 f6 f7 f8 f9 f10 f11 _rest <<<"$row"
  if is_case_completed "$case_id"; then
    log "skipping already-passed case: $case_id"
    printf '%s\tPASS\tresumed_from_state\n' "$case_id" >>"$cases_verdict_file"
    printf '%s\tPASS\t0.000\tresumed_from_state\t\n' "$case_id" >>"$cases_junit_file"
    passed_count=$((passed_count + 1))
    continue
  fi

  status_json="$("$ra8_ci" board status "$board")"
  if is_yield_requested "$status_json"; then
    log "yield requested on board $board; checkpointing and releasing lease"
    "$ra8_ci" board checkpoint "$board" >/dev/null
    release_lease
    log "waiting to re-acquire lease on board $board"
    acquire_lease
    log "lease re-acquired on board $board; continuing suite"
  fi

  case_start_t="$(now_sec)"
  case_diag_file=""
  if [ -n "$diag_dir" ]; then
    case_diag_file="${diag_dir}/$(sanitize_case_filename "$case_id").swd.json"
  fi
  case_rc=0
  if [ "$mode" = "jlink_memprobe" ]; then
    elf_path="$f4"
    symbol="$f5"
    min_advance="$f6"
    seconds="$f7"
    failure_symbol="$f8"
    max_failure_advance="$f9"
    probe_args=(
      --board "$board"
      --hex "$elf_path"
      --symbol "$symbol"
      --min-advance "$min_advance"
      --seconds "$seconds"
    )
    if [ -n "$failure_symbol" ]; then
      probe_args+=(--failure-symbol "$failure_symbol")
      if [ -n "$max_failure_advance" ]; then
        probe_args+=(--max-failure-advance "$max_failure_advance")
      fi
    fi
    log "running case (jlink_memprobe): $case_id"
    "$probe_script" "${probe_args[@]}" || case_rc=$?
  elif [ "$mode" = "uart_scrape" ]; then
    elf_path="$f4"
    expect="$f5"
    expect_negative="$f6"
    timeout_s="$f7"
    baud="$f8"
    serial_dev="$f9"
    short_ok="$f10"
    prov_wifi="${f11:-0}"
    uart_args=(
      --board "$board"
      --elf "$elf_path"
      --expect "$expect"
      --timeout "$timeout_s"
      --baud "$baud"
    )
    [ -n "$expect_negative" ] && uart_args+=(--expect-negative "$expect_negative")
    [ -n "$serial_dev" ] && uart_args+=(--serial-dev "$serial_dev")
    [ "$short_ok" = "1" ] && uart_args+=(--short-ok)
    [ "$prov_wifi" = "1" ] && uart_args+=(--provision-wifi)
    [ -n "$case_diag_file" ] && uart_args+=(--diag-out "$case_diag_file")
    log "running case (uart_scrape): $case_id"
    "$uart_script" "${uart_args[@]}" || case_rc=$?
  elif [ "$mode" = "rtt_scrape" ]; then
    elf_path="$f4"
    expect="$f5"
    expect_negative="$f6"
    buf_sym="$f7"
    buf_bytes="$f8"
    timeout_s="$f9"
    short_ok="$f10"
    rtt_args=(
      --board "$board"
      --elf "$elf_path"
      --expect "$expect"
      --buf-symbol "$buf_sym"
      --buf-bytes "$buf_bytes"
      --timeout "$timeout_s"
    )
    [ -n "$expect_negative" ] && rtt_args+=(--expect-negative "$expect_negative")
    [ "$short_ok" = "1" ] && rtt_args+=(--short-ok)
    log "running case (rtt_scrape): $case_id"
    "$rtt_script" "${rtt_args[@]}" || case_rc=$?
  elif [ "$mode" = "hil_eth_tcp" ]; then
    elf_path="$f4"
    board_ip="$f5"
    port="$f6"
    proto="$f7"
    payload_bytes="$f8"
    boot_tmo="$f9"
    probe_tmo="$f10"
    eth_args=(
      --board "$board"
      --elf "$elf_path"
      --board-ip "$board_ip"
      --port "$port"
      --proto "$proto"
      --payload-bytes "$payload_bytes"
      --boot-timeout "$boot_tmo"
      --probe-timeout "$probe_tmo"
    )
    log "running case (hil_eth_tcp): $case_id"
    "$eth_script" "${eth_args[@]}" || case_rc=$?
  elif [ "$mode" = "c6_camera_livestream" ]; then
    frame_w="$f5"
    frame_h="$f6"
    if [ -z "$camera_script" ] || [ ! -x "$camera_script" ]; then
      echo "run_hil_suite.sh: camera script not executable for $case_id: ${camera_script:-unset}" >&2
      case_rc=1
    else
      log "running case (c6_camera_livestream): $case_id"
      "$camera_script" --app-dir "${repo_root}/${case_id}" --width "$frame_w" --height "$frame_h" || case_rc=$?
    fi
  else
    echo "run_hil_suite.sh: unsupported mode: $mode" >&2
    exit 2
  fi

  if [ "$case_rc" -ne 0 ] && [ "$post_por" != "1" ]; then
    if [ "$mode" != "uart_scrape" ] || [ -z "$case_diag_file" ] || [ ! -s "$case_diag_file" ]; then
      capture_suite_swd_diag "$case_id" "$case_diag_file"
    fi
  fi

  por_rc=0
  if [ "$post_por" = "1" ]; then
    log "running post-case POR recovery ($case_id)"
    "$exit_low_power_script" --board "$board" --recovery-elf "$recovery_elf" || por_rc=$?
    if [ "$case_rc" -ne 0 ] || [ "$por_rc" -ne 0 ]; then
      if [ "$mode" != "uart_scrape" ] || [ -z "$case_diag_file" ] || [ ! -s "$case_diag_file" ]; then
        capture_suite_swd_diag "$case_id" "$case_diag_file"
      fi
    fi
  fi

  case_end_t="$(now_sec)"
  case_dur="$(elapsed_sec "$case_start_t" "$case_end_t")"

  if [ "$case_rc" -ne 0 ] || [ "$por_rc" -ne 0 ]; then
    failed_count=$((failed_count + 1))
    printf 'HIL_CASE_VERDICT id=%s verdict=FAIL rc=%d\n' "$case_id" "$case_rc"
    printf '%s\tFAIL\tcase_rc=%d,por_rc=%d\n' "$case_id" "$case_rc" "$por_rc" >>"$cases_verdict_file"
    printf '%s\tFAIL\t%s\tcase_rc=%d,por_rc=%d\t%s\n' "$case_id" "$case_dur" "$case_rc" "$por_rc" "$case_diag_file" >>"$cases_junit_file"
    if [ "$max_failures" -gt 0 ] && [ "$failed_count" -ge "$max_failures" ]; then
      printf 'HIL_SUMMARY verdict=FAIL exit_code=1 board=%s lane=%s passed=%d failed=%d skipped=0 total=%d\n' \
        "$board" "$resolved_lane" "$passed_count" "$failed_count" "${#normalized_cases[@]}"
      write_summary_if_requested "FAIL" 1 "" "$coproc_summary_json"
      exit 1
    fi
    log "failed case ($failed_count/${max_failures}): $case_id (continuing)"
    continue
  fi

  record_passed_case "$case_id"
  printf 'HIL_CASE_VERDICT id=%s verdict=PASS\n' "$case_id"
  printf '%s\tPASS\t\n' "$case_id" >>"$cases_verdict_file"
  printf '%s\tPASS\t%s\t\t\n' "$case_id" "$case_dur" >>"$cases_junit_file"
  passed_count=$((passed_count + 1))
  log "passed case: $case_id"
done

if [ "$failed_count" -gt 0 ]; then
  release_lease
  printf 'HIL_SUMMARY verdict=FAIL exit_code=1 board=%s lane=%s passed=%d failed=%d skipped=0 total=%d\n' \
    "$board" "$resolved_lane" "$passed_count" "$failed_count" "${#normalized_cases[@]}"
  write_summary_if_requested "FAIL" 1 "" "$coproc_summary_json"
  log "suite finished with ${failed_count} failure(s) for board $board"
  exit 1
fi

if [ -n "$post_run_check" ]; then
  log "running post-run SWD check on board $board"
  "$post_run_check" check --board-id "$board" --deployment-file "$deployment_file" --mode swd --json
fi

release_lease
printf 'HIL_SUMMARY verdict=PASS exit_code=0 board=%s lane=%s passed=%d failed=0 skipped=0 total=%d\n' \
  "$board" "$resolved_lane" "$passed_count" "${#normalized_cases[@]}"
write_summary_if_requested "PASS" 0 "" "$coproc_summary_json"
log "suite completed for board $board"
