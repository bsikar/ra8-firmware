#!/bin/bash -p
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# Cooperative HIL suite runner with atomic progress state and yield/resume support.
set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

usage() {
  cat <<'EOF'
Usage: run_hil_suite.sh --board <id> (--manifest <file> | --case <spec>...) [options]
  --board <id>             Target board ID (ek-ra8d2, fpb-ra8e1, fpb-ra4t1)
  --manifest <file>        Manifest file of case_id|elf_path|symbol|min_advance|seconds[|failure_symbol|max_failure_advance]
  --case <spec>            Repeatable inline case spec in the same format
  --state-file <path>      Completed case state file (default: .hil-suite-<board>.state)
  --class <human|ci|agent> Lease priority class (default: ci)
  --lease-duration <dur>   Lease duration per grant (default: 30m)
  --why <reason>           Lease reason string (default: "hil suite")
  --benchci <bin>          benchci binary path (default: ${BENCHCI_BIN:-/usr/local/bin/benchci})
  --probe-script <path>    Probe script path (default: sibling jlink_memprobe.sh)
  -h, --help               Show this help message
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
lease_duration="30m"
why="hil suite"
benchci="${BENCHCI_BIN:-/usr/local/bin/benchci}"
probe_script="${script_dir}/jlink_memprobe.sh"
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
  echo "run_hil_suite.sh: --class must be human, ci, or agent" >&2
  exit 2
  ;;
esac

if [ -z "$state_file" ]; then
  state_file=".hil-suite-${board}.state"
fi

if [ ! -x "$benchci" ] && ! command -v "$benchci" >/dev/null 2>&1; then
  echo "run_hil_suite.sh: benchci executable not found: $benchci" >&2
  exit 2
fi

if [ ! -x "$probe_script" ]; then
  echo "run_hil_suite.sh: probe script not executable: $probe_script" >&2
  exit 2
fi

declare -a cases=()
if [ -n "$manifest_file" ]; then
  if [ ! -f "$manifest_file" ]; then
    echo "run_hil_suite.sh: manifest file not found: $manifest_file" >&2
    exit 2
  fi
  while IFS= read -r raw_line || [ -n "$raw_line" ]; do
    raw_line="${raw_line%$'\r'}"
    [[ "$raw_line" =~ ^[[:space:]]*$ ]] && continue
    [[ "$raw_line" =~ ^[[:space:]]*# ]] && continue
    cases+=("$raw_line")
  done <"$manifest_file"
fi

if [ "${#cli_cases[@]}" -gt 0 ]; then
  cases+=("${cli_cases[@]}")
fi

if [ "${#cases[@]}" -eq 0 ]; then
  echo "run_hil_suite.sh: at least one case via --manifest or --case is required" >&2
  exit 2
fi

validate_case_spec() {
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
}

for spec in "${cases[@]}"; do
  validate_case_spec "$spec"
done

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
    if jq -e '(.Phase == "yield_requested") or (.phase == "yield_requested") or (.yield_requested == true)' >/dev/null 2>&1 <<<"$json"; then
      return 0
    fi
    return 1
  elif command -v python3 >/dev/null 2>&1; then
    if python3 -c 'import json, sys; d = json.load(sys.stdin); sys.exit(0 if (d.get("Phase") == "yield_requested" or d.get("phase") == "yield_requested" or d.get("yield_requested") is True) else 1)' >/dev/null 2>&1 <<<"$json"; then
      return 0
    fi
    return 1
  fi
  printf '%s' "$json" | grep -qE '"[Pp]hase"[[:space:]]*:[[:space:]]*"yield_requested"|"yield_requested"[[:space:]]*:[[:space:]]*true'
}

acquire_lease() {
  "$benchci" board take "$board" --class "$lease_class" --why "$why" --duration "$lease_duration" >/dev/null
  leased=1
}

release_lease() {
  if [ "${leased:-0}" -eq 1 ]; then
    "$benchci" board free "$board" >/dev/null
    leased=0
  fi
}

leased=0
# shellcheck disable=SC2329  # invoked via EXIT trap below
cleanup() {
  local rc=$?
  trap - EXIT INT TERM
  if [ "${leased:-0}" -eq 1 ]; then
    leased=0
    "$benchci" board free "$board" >/dev/null || true
  fi
  exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

acquire_lease

for spec in "${cases[@]}"; do
  IFS='|' read -r case_id elf_path symbol min_advance seconds failure_symbol max_failure_advance _ <<<"$spec"

  if is_case_completed "$case_id"; then
    log "skipping completed case: $case_id"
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

  log "running case: $case_id"
  "$probe_script" "${probe_args[@]}"
  record_passed_case "$case_id"
  log "passed case: $case_id"
done

release_lease
log "suite completed for board $board"
