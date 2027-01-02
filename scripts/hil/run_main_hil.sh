#!/bin/bash -p
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# Acquire an exclusive ra8-ci board lease, verify SW4 lane configuration, run
# HIL suite cases and SWD post-run check, and release cleanly.
set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
default_repo_root="$(cd -- "${script_dir}/../.." && pwd -P)"
# shellcheck source=scripts/hil/lib/jlink_common.sh
. "${script_dir}/lib/jlink_common.sh"

usage() {
  cat <<'USAGE'
Usage:
  run_main_hil.sh --board <id> --manifest <path> --why <reason> [options]
  run_main_hil.sh --board <id> --lane <name> --why <reason> [options]
  run_main_hil.sh --board <id> --elf <path> --symbol <name> --why <reason> [options]
  --board <id>             Target board ID (ek-ra8d2, fpb-ra8e1, fpb-ra4t1)
  --manifest <path>        Resolved hil-manifest.json driving multi-case suite
  --lane <name>            HIL lane name (default, hil, c6)
  --lanes-config <path>    Lane hardware declaration JSON (default: ci/hil-lanes.json)
  --ci-config <path>       CI config JSON (default: ci/ci-config.json)
  --repo-root <path>       Repository root (default: inferred from script location)
  --elf <path>             Path to the EIL-produced firmware ELF (single-case mode)
  --symbol <name>          RAM counter symbol to probe (single-case mode)
  --why <reason>           Exclusive lease reason string
  --sw4-confirmed <prof>   Operator confirmation of physical SW4 DIP profile
  --sw4-actual <spec>      Observed SW4 profile or switch list
  --sw4-probe-cmd <cmd>    Automated SW4 probe command
  --rig-sw4-file <path>    Rig SW4 configuration file (.json or .env)
  --c6-probe-script <path> Pre-tier ESP32-C6 probe script
  --camera-script <path>   Camera livestream verifier script
  --summary-file <path>    Optional JSON run summary output path
  --junit-file <path>      Optional JUnit XML report output path
  --diag-dir <dir>         Optional directory for per-failed-case SWD diagnostic dumps
  --continue-on-failure    Continue executing remaining cases after a case failure
  --max-failures <N>       Stop after N failed cases (0 = unlimited; default: 1)
  --swd-speed <khz>        Optional SWD clock speed in kHz exported as RA8_HIL_SWD_SPEED_KHZ
  --skip-exit-code <N>     Exit code for clean tier SKIP (default: 0)
  --min-advance <N>        Minimum expected u32 advance (default: 5)
  --seconds <S>            Observation window in seconds (default: 3)
  --lease-duration <dur>   ra8-ci lease duration (default: manifest value or 15m)
  --class <ci|human|agent> ra8-ci lease priority class (default: ci)
  --ra8-probe <bin>        ra8_probe binary override (exported as RA8_PROBE_BIN)
  --state-file <path>      Suite state file (default: .hil-suite-<board>.state)
  -h, --help               Show this help message
USAGE
}

require_arg() {
  if [ "$#" -lt 2 ] || [ -z "${2:-}" ]; then
    echo "run_main_hil.sh: $1 requires a value" >&2
    exit 2
  fi
}

board=""
manifest=""
lane=""
repo_root="$default_repo_root"
lanes_config=""
ci_config=""
elf=""
symbol=""
why=""
sw4_confirmed=""
sw4_actual=""
sw4_probe_cmd=""
rig_sw4_file=""
c6_probe_script="${RA8_HIL_C6_PROBE_SCRIPT:-${script_dir}/c6_coprocessor_probe.sh}"
camera_script="${RA8_HIL_CAMERA_SCRIPT:-}"
summary_file=""
junit_file=""
diag_dir="${RA8_HIL_DIAG_DIR:-}"
continue_on_failure="0"
max_failures=""
swd_speed_khz="${RA8_HIL_SWD_SPEED_KHZ:-}"
skip_exit_code="0"
min_advance="5"
seconds="3"
lease_duration=""
lease_class="${RA8_HIL_LEASE_CLASS:-ci}"
state_file=""
ra8_ci="${RA8_CI_BIN:-/usr/local/bin/ra8-ci}"
ra8_probe_bin="${RA8_PROBE_BIN:-}"
probe_script="${RA8_HIL_PROBE_SCRIPT:-${script_dir}/jlink_memprobe.sh}"
uart_script="${RA8_HIL_UART_SCRIPT:-${script_dir}/uart_scrape.sh}"
rtt_script="${RA8_HIL_RTT_SCRIPT:-${script_dir}/rtt_scrape.sh}"
eth_script="${RA8_HIL_ETH_SCRIPT:-${script_dir}/eth_tcp.sh}"
exit_low_power_script="${RA8_HIL_EXIT_LOW_POWER_SCRIPT:-${script_dir}/exit_low_power.sh}"
suite_script="${script_dir}/run_hil_suite.sh"
emu_hil_tool="${script_dir}/../emu/ra8_emu_hil.sh"
post_run_check="${RA8_HIL_POST_RUN_CHECK:-/usr/local/libexec/ra8-ci-post-run-check.py}"
deployment_file="${RA8_HIL_DEPLOYMENT_FILE:-/etc/ra8-ci/deployment.yml}"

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
      manifest="$2"
      shift 2
      ;;
    --lane)
      require_arg "$1" "${2:-}"
      lane="$2"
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
    --elf)
      require_arg "$1" "${2:-}"
      elf="$2"
      shift 2
      ;;
    --symbol)
      require_arg "$1" "${2:-}"
      symbol="$2"
      shift 2
      ;;
    --why)
      require_arg "$1" "${2:-}"
      why="$2"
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
    --camera-script)
      require_arg "$1" "${2:-}"
      camera_script="$2"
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
    --skip-exit-code)
      require_arg "$1" "${2:-}"
      skip_exit_code="$2"
      shift 2
      ;;
    --min-advance)
      require_arg "$1" "${2:-}"
      min_advance="$2"
      shift 2
      ;;
    --seconds)
      require_arg "$1" "${2:-}"
      seconds="$2"
      shift 2
      ;;
    --lease-duration)
      require_arg "$1" "${2:-}"
      lease_duration="$2"
      shift 2
      ;;
    --class)
      require_arg "$1" "${2:-}"
      lease_class="$2"
      shift 2
      ;;
    --ra8-probe)
      require_arg "$1" "${2:-}"
      ra8_probe_bin="$2"
      shift 2
      ;;
    --state-file)
      require_arg "$1" "${2:-}"
      state_file="$2"
      shift 2
      ;;
    *)
      echo "run_main_hil.sh: unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

case "$lease_class" in
  ci | human | agent) ;;
  *)
    echo "run_main_hil.sh: unsupported --class '$lease_class'" >&2
    exit 2
    ;;
esac

case "$board" in
  ek-ra8d2 | fpb-ra8e1 | fpb-ra4t1) ;;
  "")
    echo "run_main_hil.sh: --board is required" >&2
    exit 2
    ;;
  *)
    echo "run_main_hil.sh: unsupported board '$board'" >&2
    exit 2
    ;;
esac

if [ -z "$why" ]; then
  echo "run_main_hil.sh: --why is required" >&2
  usage >&2
  exit 2
fi

if [ -z "$lanes_config" ]; then
  if [ -f "${repo_root}/ci/hil-lanes.json" ]; then
    lanes_config="${repo_root}/ci/hil-lanes.json"
  else
    lanes_config="${default_repo_root}/ci/hil-lanes.json"
  fi
fi

if [ ! -x "$ra8_ci" ] && ! command -v "$ra8_ci" >/dev/null 2>&1; then
  echo "run_main_hil.sh: ra8-ci executable not found: $ra8_ci" >&2
  exit 1
fi

if [ -n "$ra8_probe_bin" ]; then
  if [ ! -x "$ra8_probe_bin" ] && ! command -v "$ra8_probe_bin" >/dev/null 2>&1; then
    echo "run_main_hil.sh: ra8_probe executable not found: $ra8_probe_bin" >&2
    exit 1
  fi
  export RA8_PROBE_BIN="$ra8_probe_bin"
fi

if [ ! -x "$probe_script" ]; then
  echo "run_main_hil.sh: probe script not executable: $probe_script" >&2
  exit 1
fi

if [ ! -x "$post_run_check" ]; then
  echo "run_main_hil.sh: post-run check script not executable: $post_run_check" >&2
  exit 1
fi

if [ ! -f "$deployment_file" ]; then
  echo "run_main_hil.sh: deployment file not found: $deployment_file" >&2
  exit 1
fi

ra8_hil_apply_deployment_env "$deployment_file" "$board"

if [ -n "$manifest" ] || { [ -n "$lane" ] && [ -z "$elf" ]; }; then
  if [ -n "$manifest" ] && [ ! -f "$manifest" ]; then
    echo "run_main_hil.sh: manifest not found: $manifest" >&2
    exit 1
  fi
  echo "==> Board: $board"
  [ -n "$manifest" ] && echo "==> Manifest: $manifest"
  [ -n "$lane" ] && echo "==> Lane: $lane"
  if [ -n "$manifest" ]; then
    if python3 "${script_dir}/verify_manifest_adapter.py" --manifest "$manifest" --board "$board" --detect-only; then
      adapted_manifest="$(mktemp "${TMPDIR:-/tmp}/ra8_verify_hil_manifest.XXXXXX.json")"
      trap 'rm -f "$adapted_manifest"' EXIT
      adapt_args=(
        --manifest "$manifest"
        --board "$board"
        --out "$adapted_manifest"
      )
      [ -n "$lane" ] && adapt_args+=(--lane "$lane")
      if [ -n "$ci_config" ] && [ -f "$ci_config" ]; then
        adapt_args+=(--ci-config "$ci_config")
      elif [ -f "${repo_root}/ci/ci-config.json" ]; then
        adapt_args+=(--ci-config "${repo_root}/ci/ci-config.json")
      fi
      python3 "${script_dir}/verify_manifest_adapter.py" "${adapt_args[@]}"
      manifest="$adapted_manifest"
      echo "==> Adapted verify.zon manifest -> $manifest"
    fi
    "$emu_hil_tool" manifest-hashes --manifest "$manifest"
  fi
  suite_args=(
    --board "$board"
    --lanes-config "$lanes_config"
    --repo-root "$repo_root"
    --class "$lease_class"
    --why "$why"
    --ra8-ci "$ra8_ci"
    --probe-script "$probe_script"
    --uart-script "$uart_script"
    --rtt-script "$rtt_script"
    --eth-script "$eth_script"
    --c6-probe-script "$c6_probe_script"
    --exit-low-power-script "$exit_low_power_script"
    --post-run-check "$post_run_check"
    --deployment-file "$deployment_file"
    --skip-exit-code "$skip_exit_code"
  )
  [ -n "$manifest" ] && suite_args+=(--manifest "$manifest")
  [ -n "$ra8_probe_bin" ] && suite_args+=(--ra8-probe "$ra8_probe_bin")
  [ -n "$lane" ] && suite_args+=(--lane "$lane")
  [ -n "$ci_config" ] && suite_args+=(--ci-config "$ci_config")
  [ -n "$sw4_confirmed" ] && suite_args+=(--sw4-confirmed "$sw4_confirmed")
  [ -n "$sw4_actual" ] && suite_args+=(--sw4-actual "$sw4_actual")
  [ -n "$sw4_probe_cmd" ] && suite_args+=(--sw4-probe-cmd "$sw4_probe_cmd")
  [ -n "$rig_sw4_file" ] && suite_args+=(--rig-sw4-file "$rig_sw4_file")
  [ -n "$camera_script" ] && suite_args+=(--camera-script "$camera_script")
  [ -n "$summary_file" ] && suite_args+=(--summary-file "$summary_file")
  [ -n "$junit_file" ] && suite_args+=(--junit-file "$junit_file")
  [ -n "$diag_dir" ] && suite_args+=(--diag-dir "$diag_dir")
  [ "$continue_on_failure" = "1" ] && suite_args+=(--continue-on-failure)
  [ -n "$max_failures" ] && suite_args+=(--max-failures "$max_failures")
  [ -n "$swd_speed_khz" ] && suite_args+=(--swd-speed "$swd_speed_khz")
  [ -n "$lease_duration" ] && suite_args+=(--lease-duration "$lease_duration")
  [ -n "$state_file" ] && suite_args+=(--state-file "$state_file")
  exec "$suite_script" "${suite_args[@]}"
fi

if [ -z "$elf" ] || [ -z "$symbol" ]; then
  echo "run_main_hil.sh: --manifest, --lane, OR (--elf and --symbol) are required" >&2
  usage >&2
  exit 2
fi

# Verify SW4 before flashing in single-case mode as well.
sw4_args=(--config "$lanes_config" --repo-root "$repo_root" check-sw4 --board "$board")
[ -n "$lane" ] && sw4_args+=(--lane "$lane")
[ -n "$sw4_confirmed" ] && sw4_args+=(--sw4-confirmed "$sw4_confirmed")
[ -n "$sw4_actual" ] && sw4_args+=(--sw4-actual "$sw4_actual")
[ -n "$sw4_probe_cmd" ] && sw4_args+=(--sw4-probe-cmd "$sw4_probe_cmd")
[ -n "$rig_sw4_file" ] && sw4_args+=(--rig-sw4-file "$rig_sw4_file")
[ -n "$deployment_file" ] && [ -f "$deployment_file" ] && sw4_args+=(--deployment-file "$deployment_file")

sw4_rc=0
sw4_result_json="$("$emu_hil_tool" hil-lanes "${sw4_args[@]}")" || sw4_rc=$?
if [ "$sw4_rc" -eq 78 ]; then
  printf 'HIL_SUMMARY verdict=CONFIG_ERROR exit_code=78 board=%s lane=%s passed=0 failed=0 skipped=0 total=1\n' \
    "$board" "${lane:-default}"
  if [ -n "$summary_file" ]; then
    "$emu_hil_tool" hil-lanes --config "$lanes_config" --repo-root "$repo_root" write-summary \
      --output "$summary_file" --verdict CONFIG_ERROR --exit-code 78 \
      --board "$board" --lane "${lane:-default}" --sw4-json "$sw4_result_json"
  fi
  exit 78
elif [ "$sw4_rc" -ne 0 ]; then
  exit "$sw4_rc"
fi

if [ ! -f "$elf" ]; then
  echo "run_main_hil.sh: ELF not found: $elf" >&2
  exit 1
fi

if [ -z "$lease_duration" ]; then
  lease_duration="15m"
fi

elf_sha256="$(sha256sum "$elf" | awk '{print $1}')"
echo "==> Board: $board"
echo "==> ELF: $elf"
echo "==> elf_sha256=$elf_sha256"

leased=0
# shellcheck disable=SC2329  # invoked via EXIT trap
cleanup() {
  local rc=$?
  trap - EXIT INT TERM
  if [ "$leased" -eq 1 ]; then
    leased=0
    echo "==> Releasing board lease: $board"
    "$ra8_ci" board free "$board" || true
    echo "==> Post-free board status:"
    "$ra8_ci" board status "$board" || true
  fi
  exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

is_yield_requested() {
  local json="$1"
  "$emu_hil_tool" is-yield <<<"$json" >/dev/null 2>&1
}

acquire_lease() {
  local take_out
  echo "==> Acquiring exclusive board lease ($lease_class, $lease_duration): $board"
  take_out="$("$ra8_ci" board take "$board" --class "$lease_class" --why "$why" --duration "$lease_duration")"
  leased=1
  echo "==> Take response: $take_out"
  echo "==> Claim receipt:"
  "$ra8_ci" board status "$board"
}

acquire_lease

status_json="$("$ra8_ci" board status "$board")"
if is_yield_requested "$status_json"; then
  echo "==> yield_requested observed before probe; checkpointing, freeing, and re-acquiring"
  "$ra8_ci" board checkpoint "$board" >/dev/null
  "$ra8_ci" board free "$board" >/dev/null
  leased=0
  acquire_lease
fi

echo "==> Running HIL memprobe: $board ($symbol, min_advance=$min_advance, seconds=$seconds)"
probe_out="$("$probe_script" --board "$board" --hex "$elf" --symbol "$symbol" --min-advance "$min_advance" --seconds "$seconds")"
printf '%s\n' "$probe_out"

echo "==> Running SWD post-run check: $board"
check_out="$("$post_run_check" check --board-id "$board" --deployment-file "$deployment_file" --mode swd --json)"
printf '%s\n' "$check_out"

"$ra8_ci" board free "$board" >/dev/null
leased=0
echo "==> Post-free board status:"
"$ra8_ci" board status "$board"
