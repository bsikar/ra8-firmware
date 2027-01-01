#!/bin/bash -p
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# SHEBANG-SECURITY: -p blocks BASH_ENV and exported-function startup injection.
#
# run_sprint4_hil_matrix.sh -- Sprint 4 physical HIL verification driver for
# star-hil (EK-RA8D2, FPB-RA8E1, FPB-RA4T1) covering RA8FW-2666.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd -P)"

SPRINT4_EK_RA8D2_CASES=(
  "examples/ek_ra8d2/sprint4_hal_hil"
  "examples/ek_ra8d2/sprint4_boot_gwca_hil"
  "examples/ek_ra8d2/sprint4_storage_vault_hil"
  "examples/ek_ra8d2/fat32_atomic_demo"
  "examples/ek_ra8d2/secure_app_vault_persist_demo"
  "examples/ek_ra8d2/mipi_dsi_probe"
  "examples/ek_ra8d2/vin_capture_demo"
)
SPRINT4_FPB_RA8E1_CASES=(
  "examples/fpb_ra8e1/clock_pwr_fpb_ra8e1"
)
SPRINT4_FPB_RA4T1_CASES=(
  "examples/fpb_ra4t1/clock_pwr_fpb_ra4t1"
)

validate_matrix_contracts() {
  local root="$1"
  local case_rel
  for case_rel in "${SPRINT4_EK_RA8D2_CASES[@]}" "${SPRINT4_FPB_RA8E1_CASES[@]}" "${SPRINT4_FPB_RA4T1_CASES[@]}"; do
    if [ ! -f "${root}/${case_rel}/app.zon" ]; then
      printf 'run_sprint4_hil_matrix.sh: missing app.zon for %s
' "$case_rel" >&2
      return 1
    fi
    if [ ! -f "${root}/${case_rel}/verify.zon" ]; then
      printf 'run_sprint4_hil_matrix.sh: missing verify.zon for %s
' "$case_rel" >&2
      return 1
    fi
  done
}

print_matrix() {
  printf 'board	case	expect_contract
'
  local case_rel
  for case_rel in "${SPRINT4_EK_RA8D2_CASES[@]}"; do
    printf 'ek-ra8d2	%s	verify.zon
' "$case_rel"
  done
  for case_rel in "${SPRINT4_FPB_RA8E1_CASES[@]}"; do
    printf 'fpb-ra8e1	%s	verify.zon
' "$case_rel"
  done
  for case_rel in "${SPRINT4_FPB_RA4T1_CASES[@]}"; do
    printf 'fpb-ra4t1	%s	verify.zon
' "$case_rel"
  done
}

run_selftest() {
  validate_matrix_contracts "$REPO_ROOT"
  local count
  count="$(print_matrix | tail -n +2 | wc -l | tr -d ' ')"
  if [ "$count" -lt 9 ]; then
    printf 'run_sprint4_hil_matrix.sh --selftest: expected >=9 cases, got %s
' "$count" >&2
    return 1
  fi
  echo "run_sprint4_hil_matrix.sh --selftest: PASS (${count} Sprint 4 HIL targets verified)"
}

case "${1:-}" in
  --selftest)
    run_selftest
    exit 0
    ;;
  --list)
    validate_matrix_contracts "$REPO_ROOT"
    print_matrix
    exit 0
    ;;
  --help | -h)
    cat <<'EOF'
Usage:
  run_sprint4_hil_matrix.sh --list
  run_sprint4_hil_matrix.sh --selftest
  run_sprint4_hil_matrix.sh --board <ek-ra8d2|fpb-ra8e1|fpb-ra4t1> [--dry-run]
EOF
    exit 0
    ;;
esac

BOARD="ek-ra8d2"
DRY_RUN=0
while [ $# -gt 0 ]; do
  case "$1" in
    --board)
      BOARD="${2:?--board requires a value}"
      shift 2
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    *)
      printf 'run_sprint4_hil_matrix.sh: unknown argument: %s
' "$1" >&2
      exit 2
      ;;
  esac
done

validate_matrix_contracts "$REPO_ROOT"
case "$BOARD" in
  ek-ra8d2) CASES=("${SPRINT4_EK_RA8D2_CASES[@]}") ;;
  fpb-ra8e1) CASES=("${SPRINT4_FPB_RA8E1_CASES[@]}") ;;
  fpb-ra4t1) CASES=("${SPRINT4_FPB_RA4T1_CASES[@]}") ;;
  *)
    printf 'run_sprint4_hil_matrix.sh: unsupported board: %s
' "$BOARD" >&2
    exit 2
    ;;
esac

for case_rel in "${CASES[@]}"; do
  app_name="$(basename "$case_rel")"
  if [ "$DRY_RUN" -eq 1 ]; then
    printf '[dry-run] /bin/bash -p scripts/hil/run_hil_suite.sh --board %s --filter %s
' "$BOARD" "$app_name"
  else
    /bin/bash -p "${REPO_ROOT}/scripts/hil/run_hil_suite.sh" --board "$BOARD" --filter "$app_name"
  fi
done
