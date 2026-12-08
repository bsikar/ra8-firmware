#!/bin/bash -p
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# Acquire an exclusive BenchCI board lease, run jlink_memprobe / uart_scrape cases and SWD post-run check, and release cleanly.
set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

usage() {
  cat <<'USAGE'
Usage:
  run_main_hil.sh --board <id> --manifest <path> --why <reason> [options]
  run_main_hil.sh --board <id> --elf <path> --symbol <name> --why <reason> [options]
  --board <id>             Target board ID (ek-ra8d2, fpb-ra8e1, fpb-ra4t1)
  --manifest <path>        Resolved hil-manifest.json driving multi-case suite
  --elf <path>             Path to the EIL-produced firmware ELF (single-case mode)
  --symbol <name>          RAM counter symbol to probe (single-case mode)
  --why <reason>           Exclusive lease reason string
  --min-advance <N>        Minimum expected u32 advance (default: 5)
  --seconds <S>            Observation window in seconds (default: 3)
  --lease-duration <dur>   BenchCI lease duration (default: manifest value or 15m)
  --class <ci|human|agent> BenchCI lease priority class (default: ci)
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
elf=""
symbol=""
why=""
min_advance="5"
seconds="3"
lease_duration=""
lease_class="${RA8_HIL_LEASE_CLASS:-ci}"
state_file=""
benchci="${BENCHCI_BIN:-/usr/local/bin/benchci}"
probe_script="${RA8_HIL_PROBE_SCRIPT:-${script_dir}/jlink_memprobe.sh}"
uart_script="${RA8_HIL_UART_SCRIPT:-${script_dir}/uart_scrape.sh}"
rtt_script="${RA8_HIL_RTT_SCRIPT:-${script_dir}/rtt_scrape.sh}"
eth_script="${RA8_HIL_ETH_SCRIPT:-${script_dir}/eth_tcp.sh}"
exit_low_power_script="${RA8_HIL_EXIT_LOW_POWER_SCRIPT:-${script_dir}/exit_low_power.sh}"
suite_script="${script_dir}/run_hil_suite.sh"
post_run_check="${RA8_HIL_POST_RUN_CHECK:-/usr/local/libexec/ra8ci-post-run-check.py}"
deployment_file="${RA8_HIL_DEPLOYMENT_FILE:-/etc/ra8ci/deployment.yml}"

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

if [ ! -x "$benchci" ] && ! command -v "$benchci" >/dev/null 2>&1; then
  echo "run_main_hil.sh: benchci executable not found: $benchci" >&2
  exit 1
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

if [ -n "$manifest" ]; then
  if [ ! -f "$manifest" ]; then
    echo "run_main_hil.sh: manifest not found: $manifest" >&2
    exit 1
  fi
  echo "==> Board: $board"
  echo "==> Manifest: $manifest"
  python3 - "$manifest" <<'PY'
import hashlib, json, sys
from pathlib import Path
m = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
for c in m.get("cases", []):
    p = Path(c["elf"])
    if not p.is_file():
        print(f"run_main_hil.sh: missing ELF for {c['id']}: {p}", file=sys.stderr)
        sys.exit(1)
    digest = hashlib.sha256(p.read_bytes()).hexdigest()
    print(f"==> Case: {c['id']} ({c['mode']}) elf={p} sha256={digest}")
PY
  suite_args=(
    --board "$board"
    --manifest "$manifest"
    --class "$lease_class"
    --why "$why"
    --benchci "$benchci"
    --probe-script "$probe_script"
    --uart-script "$uart_script"
    --rtt-script "$rtt_script"
    --eth-script "$eth_script"
    --exit-low-power-script "$exit_low_power_script"
    --post-run-check "$post_run_check"
    --deployment-file "$deployment_file"
  )
  [ -n "$lease_duration" ] && suite_args+=(--lease-duration "$lease_duration")
  [ -n "$state_file" ] && suite_args+=(--state-file "$state_file")
  exec "$suite_script" "${suite_args[@]}"
fi

if [ -z "$elf" ] || [ -z "$symbol" ]; then
  echo "run_main_hil.sh: --manifest OR (--elf and --symbol) are required" >&2
  usage >&2
  exit 2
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
    "$benchci" board free "$board" || true
    echo "==> Post-free board status:"
    "$benchci" board status "$board" || true
  fi
  exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

is_yield_requested() {
  local json="$1"
  python3 -c 'import json, sys; d = json.load(sys.stdin); sys.exit(0 if (d.get("Phase") == "yield_requested" or d.get("phase") == "yield_requested" or d.get("yield_requested") is True) else 1)' >/dev/null 2>&1 <<<"$json"
}

acquire_lease() {
  local take_out
  echo "==> Acquiring exclusive board lease ($lease_class, $lease_duration): $board"
  take_out="$("$benchci" board take "$board" --class "$lease_class" --why "$why" --duration "$lease_duration")"
  leased=1
  echo "==> Take response: $take_out"
  echo "==> Claim receipt:"
  "$benchci" board status "$board"
}

acquire_lease

status_json="$("$benchci" board status "$board")"
if is_yield_requested "$status_json"; then
  echo "==> yield_requested observed before probe; checkpointing, freeing, and re-acquiring"
  "$benchci" board checkpoint "$board" >/dev/null
  "$benchci" board free "$board" >/dev/null
  leased=0
  acquire_lease
fi

echo "==> Running HIL memprobe: $board ($symbol, min_advance=$min_advance, seconds=$seconds)"
probe_out="$("$probe_script" --board "$board" --hex "$elf" --symbol "$symbol" --min-advance "$min_advance" --seconds "$seconds")"
printf '%s\n' "$probe_out"

echo "==> Running SWD post-run check: $board"
check_out="$("$post_run_check" check --board-id "$board" --deployment-file "$deployment_file" --mode swd --json)"
printf '%s\n' "$check_out"

"$benchci" board free "$board" >/dev/null
leased=0
echo "==> Post-free board status:"
"$benchci" board status "$board"
