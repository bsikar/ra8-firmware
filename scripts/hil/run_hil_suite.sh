#!/bin/bash -p
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# Cooperative HIL suite runner with atomic progress state and yield/resume support.
set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

usage() {
  cat <<'EOF'
Usage: run_hil_suite.sh --board <id> (--manifest <file> | --case <spec>...) [options]
  --board <id>                     Target board ID (ek-ra8d2, fpb-ra8e1, fpb-ra4t1)
  --manifest <file>                JSON manifest (hil-manifest.json) or pipe-delimited case list
  --case <spec>                    Repeatable inline case spec (case_id|elf|symbol|min|sec[|fsym|fmax])
  --state-file <path>              Completed case state file (default: .hil-suite-<board>.state)
  --class <human|ci|agent>         Lease priority class (default: ci)
  --lease-duration <dur>           Lease duration per grant (default: manifest lease_duration or 30m)
  --why <reason>                   Lease reason string (default: "hil suite")
  --benchci <bin>                  benchci binary path (default: ${BENCHCI_BIN:-/usr/local/bin/benchci})
  --probe-script <path>            Memprobe script path (default: sibling jlink_memprobe.sh)
  --uart-script <path>             UART scrape script path (default: sibling uart_scrape.sh)
  --rtt-script <path>              RTT scrape script path (default: sibling rtt_scrape.sh)
  --eth-script <path>              Ethernet wire test script path (default: sibling eth_tcp.sh)
  --exit-low-power-script <path>   POR recovery script path (default: sibling exit_low_power.sh)
  --post-run-check <path>          Optional SWD post-run check script run before releasing lease
  --deployment-file <path>         Deployment YAML passed to --post-run-check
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
state_file=""
lease_class="ci"
lease_duration=""
why="hil suite"
benchci="${BENCHCI_BIN:-/usr/local/bin/benchci}"
probe_script="${script_dir}/jlink_memprobe.sh"
uart_script="${script_dir}/uart_scrape.sh"
rtt_script="${script_dir}/rtt_scrape.sh"
eth_script="${script_dir}/eth_tcp.sh"
exit_low_power_script="${script_dir}/exit_low_power.sh"
post_run_check=""
deployment_file="${RA8_HIL_DEPLOYMENT_FILE:-/etc/ra8ci/deployment.yml}"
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
    --benchci)
      require_arg "$1" "${2:-}"
      benchci="$2"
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

case "$lease_class" in
  human | ci | agent) ;;
  *)
    echo "run_hil_suite.sh: unsupported --class '$lease_class'" >&2
    exit 2
    ;;
esac

if [ -n "$manifest_file" ] && [ "${#cli_cases[@]}" -gt 0 ]; then
  echo "run_hil_suite.sh: pass --manifest OR --case, not both" >&2
  exit 2
fi

if [ ! -x "$benchci" ] && ! command -v "$benchci" >/dev/null 2>&1; then
  echo "run_hil_suite.sh: benchci executable not found: $benchci" >&2
  exit 2
fi

if [ -n "$post_run_check" ] && [ ! -x "$post_run_check" ]; then
  echo "run_hil_suite.sh: post-run check script not executable: $post_run_check" >&2
  exit 2
fi

if [ -z "$state_file" ]; then
  state_file=".hil-suite-${board}.state"
fi

declare -a normalized_cases=()
uses_memprobe=0
uses_uart_scrape=0
uses_rtt_scrape=0
uses_eth_tcp=0
uses_post_por=0
manifest_lease_duration=""
recovery_elf=""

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
    parsed_meta="$(python3 - "$manifest_file" "$board" "$manifest_dir" <<'PY'
import json
import re
import sys
from pathlib import Path

manifest_path = Path(sys.argv[1])
expected_board = sys.argv[2]
manifest_dir = Path(sys.argv[3])
CANONICAL_PATH_RE = re.compile(r"^[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)+$")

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
lease_dur = str(data.get("lease_duration") or "")
print(f"LEASE\x1f{lease_dur}")

rec_elf = str(data.get("recovery_elf") or "")
if rec_elf:
    rec_path = Path(rec_elf)
    if not rec_path.is_absolute() and not rec_path.exists():
        alt = manifest_dir / rec_elf
        if alt.exists():
            rec_elf = str(alt)
    print(f"RECOVERY\x1f{rec_elf}")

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

    elf = str(c.get("elf") or "")
    if not elf:
        print(f"run_hil_suite.sh: case '{cid}' missing elf path", file=sys.stderr)
        sys.exit(2)
    elf_path = Path(elf)
    if not elf_path.is_absolute() and not elf_path.exists():
        alt = manifest_dir / elf
        if alt.exists():
            elf = str(alt)

    post_por = "1" if c.get("post_power_cycle_halt") else "0"
    mode = str(c.get("mode") or "jlink_memprobe")
    if mode == "jlink_memprobe":
        sym = str(c.get("symbol") or "")
        min_adv = str(c.get("min_advance") if c.get("min_advance") is not None else 5)
        secs = str(c.get("seconds") if c.get("seconds") is not None else 3)
        fsym = str(c.get("failure_symbol") or "")
        fmax = str(c.get("max_failure_advance") if c.get("max_failure_advance") is not None else "")
        if not sym:
            print(f"run_hil_suite.sh: case '{cid}' missing symbol", file=sys.stderr)
            sys.exit(2)
        fields = [mode, post_por, cid, elf, sym, min_adv, secs, fsym, fmax]
    elif mode == "uart_scrape":
        expect = str(c.get("expect") or "")
        expect_neg = str(c.get("expect_negative") or "")
        timeout_s = str(c.get("timeout_s") if c.get("timeout_s") is not None else 10)
        baud = str(c.get("baud") if c.get("baud") is not None else default_baud)
        serial_dev = str(c.get("serial_device") or default_uart)
        short_ok = "1" if c.get("expect_short_ok") else "0"
        if not expect:
            print(f"run_hil_suite.sh: case '{cid}' missing expect", file=sys.stderr)
            sys.exit(2)
        fields = [mode, post_por, cid, elf, expect, expect_neg, timeout_s, baud, serial_dev, short_ok]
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
        fields = [mode, post_por, cid, elf, expect, expect_neg, buf_sym, buf_bytes, timeout_s, short_ok]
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
        fields = [mode, post_por, cid, elf, board_ip, port, proto, payload_bytes, boot_tmo, probe_tmo]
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
      elif [[ "$row" == RECOVERY$'\x1f'* ]]; then
        recovery_elf="${row#RECOVERY$'\x1f'}"
      elif [[ "$row" == CASE$'\x1f'* ]]; then
        payload="${row#CASE$'\x1f'}"
        case "$payload" in
          jlink_memprobe$'\x1f'*) uses_memprobe=1 ;;
          uart_scrape$'\x1f'*) uses_uart_scrape=1 ;;
          rtt_scrape$'\x1f'*) uses_rtt_scrape=1 ;;
          hil_eth_tcp$'\x1f'*) uses_eth_tcp=1 ;;
        esac
        if [[ "$payload" == *$'\x1f1\x1f'* ]]; then
          uses_post_por=1
        fi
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
  normalized_cases+=("jlink_memprobe"$'\x1f'"0"$'\x1f'"$case_id"$'\x1f'"$elf_path"$'\x1f'"$symbol"$'\x1f'"$min_advance"$'\x1f'"$seconds"$'\x1f'"$failure_symbol"$'\x1f'"$max_failure_advance")
}

for spec in "${cli_cases[@]}"; do
  validate_legacy_case_spec "$spec"
done

if [ "${#normalized_cases[@]}" -eq 0 ]; then
  echo "run_hil_suite.sh: at least one case via --manifest or --case is required" >&2
  exit 2
fi

if [ -z "$lease_duration" ]; then
  lease_duration="${manifest_lease_duration:-30m}"
fi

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

leased=0
cleanup() {
  local rc=$?
  trap - EXIT INT TERM
  if [ "$leased" -eq 1 ]; then
    leased=0
    log "releasing board lease: $board"
    "$benchci" board free "$board" >/dev/null 2>&1 || true
  fi
  exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

acquire_lease() {
  log "acquiring $lease_class lease on $board ($lease_duration)"
  "$benchci" board take "$board" --class "$lease_class" --why "$why" --duration "$lease_duration" >/dev/null
  leased=1
}

release_lease() {
  if [ "$leased" -eq 1 ]; then
    leased=0
    log "releasing board lease: $board"
    "$benchci" board free "$board" >/dev/null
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
  log "all ${#normalized_cases[@]} cases already completed in $state_file"
  exit 0
fi

acquire_lease

for row in "${normalized_cases[@]}"; do
  IFS=$'\x1f' read -r mode post_por case_id f4 f5 f6 f7 f8 f9 f10 _rest <<<"$row"
  if is_case_completed "$case_id"; then
    log "skipping already-passed case: $case_id"
    continue
  fi

  status_json="$("$benchci" board status "$board")"
  if is_yield_requested "$status_json"; then
    log "yield requested on board $board; checkpointing and releasing lease"
    "$benchci" board checkpoint "$board" >/dev/null
    release_lease
    log "waiting to re-acquire lease on board $board"
    acquire_lease
    log "lease re-acquired on board $board; continuing suite"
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
  else
    echo "run_hil_suite.sh: unsupported mode: $mode" >&2
    exit 2
  fi

  por_rc=0
  if [ "$post_por" = "1" ]; then
    log "running post-case POR recovery ($case_id)"
    "$exit_low_power_script" --board "$board" --recovery-elf "$recovery_elf" || por_rc=$?
  fi

  if [ "$case_rc" -ne 0 ] || [ "$por_rc" -ne 0 ]; then
    exit 1
  fi

  record_passed_case "$case_id"
  log "passed case: $case_id"
done

if [ -n "$post_run_check" ]; then
  log "running post-run SWD check on board $board"
  "$post_run_check" check --board-id "$board" --deployment-file "$deployment_file" --mode swd --json
fi

release_lease
log "suite completed for board $board"
