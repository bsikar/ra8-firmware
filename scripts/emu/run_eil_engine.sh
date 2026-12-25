#!/bin/bash -p
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# SHEBANG-SECURITY: -p blocks BASH_ENV and exported-function startup injection.
#
# RFC 0002 EIL execution dispatcher supporting:
#   - legacy : runs scripts/emu/eil_all.sh
#   - shadow : runs both eil_all.sh and ra8_eil on identical built ELFs + eil_parity.py
#   - lib    : runs tools/eil_harness ra8_eil directly (<2-min rollback to legacy via
#              ci/ci-config.json emulator.eil_engine or RA8_EIL_ENGINE=legacy)

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
REPO_ROOT="$(cd -- "${SCRIPT_DIR}/../.." && pwd -P)"

usage() {
  cat <<'EOF'
Usage: run_eil_engine.sh [options]
  --engine <legacy|shadow|lib>   Override EIL engine (default: ci/ci-config.json or RA8_EIL_ENGINE)
  --board <board>                Board filter for ra8_eil (ek-ra8d2|fpb-ra8e1|fpb-ra4t1|ra8p1)
  --manifest <path>              Path to ra8_verify manifest.json (for shadow/lib)
  --ra8-eil <path>               Path to compiled ra8_eil binary
  --eil-all <path>               Path to legacy eil_all.sh (default: scripts/emu/eil_all.sh)
  --artifacts <dir>              Artifacts/reports output directory
  --history <path>               Optional parity streak JSON path (shadow mode)
  --run-id <id>                  Run identifier for streak history
  --sha <sha>                    Commit SHA for streak history
  --max-wall-ratio <float>       Max lib/bin wall ratio (default: 0.85)
  --non-blocking                 Do not fail exit code on shadow parity diff
  --only <app>                   Filter single app name
  -j, --jobs <N>                 Parallel worker count
  --selftest                     Run self-contained legacy/shadow/lib mock tests
  -h, --help                     Show this help
EOF
}

require_arg() {
  if [ "$#" -lt 2 ] || [ -z "${2:-}" ]; then
    printf 'run_eil_engine.sh: %s requires a value\n' "$1" >&2
    exit 2
  fi
}

run_selftest() {
  local tmp
  tmp="$(mktemp -d "${TMPDIR:-/tmp}/ra8_eil_engine_test.XXXXXX")"
  trap 'rm -rf "$tmp"' RETURN

  local mock_legacy="${tmp}/mock_eil_all.sh"
  local mock_lib="${tmp}/mock_ra8_eil.sh"
  local manifest="${tmp}/manifest.json"
  printf '{"schema_version":1,"cases":[]}\n' >"$manifest"

  cat >"$mock_legacy" <<'ML'
#!/bin/bash
set -euo pipefail
json_out=""
while [ $# -gt 0 ]; do
  case "$1" in
    --json-out) json_out="$2"; shift 2 ;;
    *) shift ;;
  esac
done
if [ -n "$json_out" ]; then
  cat >"$json_out" <<'JSON'
{"schema_version":1,"engine":"eil_all","ok":true,"wall_ms":10000,"counts":{"total":2,"passed":1,"failed":1,"skipped":0},"cases":[{"app":"blink","verdict":"PASS","elf_sha256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"},{"app":"neg_fault","verdict":"FAIL","elf_sha256":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"}]}
JSON
fi
ML
  chmod +x "$mock_legacy"

  cat >"$mock_lib" <<'MR'
#!/bin/bash
set -euo pipefail
art=""
while [ $# -gt 0 ]; do
  case "$1" in
    --artifacts) art="$2"; shift 2 ;;
    *) shift ;;
  esac
done
mkdir -p "$art"
if [ "${MOCK_LIB_MISMATCH:-0}" = "1" ]; then
  cat >"${art}/eil-report.json" <<'JSON'
{"schema_version":1,"engine":"ra8_eil","ok":false,"wall_ms":7000,"counts":{"total":2,"passed":0,"failed":2,"skipped":0,"flakes":0},"cases":[{"app":"blink","verdict":"FAIL","elf_sha256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"},{"app":"neg_fault","verdict":"FAIL","elf_sha256":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"}]}
JSON
else
  cat >"${art}/eil-report.json" <<'JSON'
{"schema_version":1,"engine":"ra8_eil","ok":true,"wall_ms":7000,"counts":{"total":2,"passed":1,"failed":1,"skipped":0,"flakes":0},"cases":[{"app":"blink","verdict":"PASS","elf_sha256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"},{"app":"neg_fault","verdict":"FAIL","elf_sha256":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"}]}
JSON
fi
MR
  chmod +x "$mock_lib"

  # 1. legacy mode
  /bin/bash -p "$0" --engine legacy --eil-all "$mock_legacy" --artifacts "${tmp}/art-legacy"

  # 2. lib mode
  /bin/bash -p "$0" --engine lib --ra8-eil "$mock_lib" --manifest "$manifest" --artifacts "${tmp}/art-lib"
  [ -f "${tmp}/art-lib/eil-report.json" ]

  # 3. shadow mode PASS + streak update
  /bin/bash -p "$0" --engine shadow --eil-all "$mock_legacy" --ra8-eil "$mock_lib" \
    --manifest "$manifest" --artifacts "${tmp}/art-shadow" --history "${tmp}/streak.json" \
    --run-id "selftest-1" --sha "1111111111111111111111111111111111111111"
  [ -f "${tmp}/art-shadow/parity-report.json" ]
  [ -f "${tmp}/streak.json" ]

  # 4. shadow mode mismatch fails unless --non-blocking
  if MOCK_LIB_MISMATCH=1 /bin/bash -p "$0" --engine shadow --eil-all "$mock_legacy" \
    --ra8-eil "$mock_lib" --manifest "$manifest" --artifacts "${tmp}/art-bad" >/dev/null 2>&1; then
    echo "expected shadow mismatch to fail" >&2
    return 1
  fi
  MOCK_LIB_MISMATCH=1 /bin/bash -p "$0" --engine shadow --non-blocking --eil-all "$mock_legacy" \
    --ra8-eil "$mock_lib" --manifest "$manifest" --artifacts "${tmp}/art-nonblock" >/dev/null

  echo "run_eil_engine.sh --selftest: PASS (legacy, lib, shadow match, shadow mismatch, non-blocking)"
}

engine="${RA8_EIL_ENGINE:-}"
board=""
manifest="${REPO_ROOT}/zig-out/verify/manifest.json"
ra8_eil_bin="${RA8_EIL_BIN:-${REPO_ROOT}/tools/eil_harness/zig-out/bin/ra8_eil}"
eil_all_bin="${SCRIPT_DIR}/eil_all.sh"
artifacts="${REPO_ROOT}/zig-out/eil-artifacts"
history=""
run_id="${GITHUB_RUN_ID:-local}"
sha="${GITHUB_SHA:-unknown}"
max_wall_ratio="0.85"
non_blocking=0
only=""
jobs=""

while [ $# -gt 0 ]; do
  case "$1" in
    -h | --help)
      usage
      exit 0
      ;;
    --selftest)
      run_selftest
      exit 0
      ;;
    --engine)
      require_arg "$1" "${2:-}"
      engine="$2"
      shift 2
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
    --ra8-eil)
      require_arg "$1" "${2:-}"
      ra8_eil_bin="$2"
      shift 2
      ;;
    --eil-all)
      require_arg "$1" "${2:-}"
      eil_all_bin="$2"
      shift 2
      ;;
    --artifacts)
      require_arg "$1" "${2:-}"
      artifacts="$2"
      shift 2
      ;;
    --history)
      require_arg "$1" "${2:-}"
      history="$2"
      shift 2
      ;;
    --run-id)
      require_arg "$1" "${2:-}"
      run_id="$2"
      shift 2
      ;;
    --sha)
      require_arg "$1" "${2:-}"
      sha="$2"
      shift 2
      ;;
    --max-wall-ratio)
      require_arg "$1" "${2:-}"
      max_wall_ratio="$2"
      shift 2
      ;;
    --non-blocking)
      non_blocking=1
      shift
      ;;
    --only)
      require_arg "$1" "${2:-}"
      only="$2"
      shift 2
      ;;
    -j | --jobs)
      require_arg "$1" "${2:-}"
      jobs="$2"
      shift 2
      ;;
    *)
      printf 'run_eil_engine.sh: unknown argument: %s\n' "$1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [ -z "$engine" ]; then
  engine="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("emulator",{}).get("eil_engine","legacy"))' "${REPO_ROOT}/ci/ci-config.json")"
fi

case "$engine" in
  legacy | shadow | lib) ;;
  *)
    printf 'run_eil_engine.sh: invalid engine %s (expected legacy|shadow|lib)\n' "$engine" >&2
    exit 2
    ;;
esac

mkdir -p "$artifacts"

run_legacy() {
  local args=()
  [ -n "$only" ] && args+=(--only "$only")
  [ -n "$jobs" ] && args+=(-j "$jobs")
  args+=(--json-out "${artifacts}/bin-verdicts.json")
  /bin/bash -p "$eil_all_bin" "${args[@]}"
}

run_lib() {
  if [ ! -x "$ra8_eil_bin" ]; then
    printf 'run_eil_engine.sh: ra8_eil binary not executable: %s\n' "$ra8_eil_bin" >&2
    exit 1
  fi
  if [ ! -f "$manifest" ]; then
    printf 'run_eil_engine.sh: verify manifest not found: %s\n' "$manifest" >&2
    exit 1
  fi
  local args=(run --manifest "$manifest" --repo-root "$REPO_ROOT" --artifacts "$artifacts")
  [ -n "$board" ] && args+=(--board "$board")
  [ -n "$only" ] && args+=(--only "$only")
  [ -n "$jobs" ] && args+=(-j "$jobs")
  "$ra8_eil_bin" "${args[@]}"
}

case "$engine" in
  legacy)
    run_legacy
    ;;
  lib)
    run_lib
    ;;
  shadow)
    legacy_rc=0
    run_legacy || legacy_rc=$?
    lib_rc=0
    run_lib || lib_rc=$?
    parity_args=(
      --bin "${artifacts}/bin-verdicts.json"
      --lib "${artifacts}/eil-report.json"
      --max-wall-ratio "$max_wall_ratio"
      --out-json "${artifacts}/parity-report.json"
      --summary-md "${artifacts}/parity-summary.md"
      --run-id "$run_id"
      --sha "$sha"
    )
    [ -n "$history" ] && parity_args+=(--history "$history")
    [ "$non_blocking" -eq 1 ] && parity_args+=(--non-blocking)
    python3 "${SCRIPT_DIR}/eil_parity.py" "${parity_args[@]}"
    if [ -n "${GITHUB_STEP_SUMMARY:-}" ] && [ -f "${artifacts}/parity-summary.md" ]; then
      cat "${artifacts}/parity-summary.md" >>"${GITHUB_STEP_SUMMARY}"
    fi
    if [ "$non_blocking" -eq 0 ] && { [ "$legacy_rc" -ne 0 ] || [ "$lib_rc" -ne 0 ]; }; then
      exit 1
    fi
    ;;
esac
