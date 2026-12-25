#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# scripts/checks/check_regen_drift.sh -- regeneration drift gate (RA8FW-1001, RA8FW-1579).
#
# Every kept generator must regenerate its committed output byte-identically.
# Native Zig generators run via `ra8_gen`; approved Pillow/FreeType offline
# font/icon asset scripts run under the locked Python environment
# (RA8_TOOL_VENV or .venv).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd -P)"

die() {
  echo "regen-drift: $*" >&2
  exit 2
}

declare -a GEN_NAMES=(
  pinouts
  widget_icons
  literata_atlas
  bluenoise_mask
  chapter_map
  comic_fixture
  comic_large_fixture
  manga_fixture
  unarch_xz_fixture
  rabook_gray8_fixture
  driver_status
  sbom_check
  rabook_parity
  display_atlases
)
run_selftest() {
  local self="${BASH_SOURCE[0]}" name py_rel
  if bash "$self" --only >/dev/null 2>&1; then
    die "selftest: --only with no names should fail"
  fi
  if bash "$self" --unknown-flag >/dev/null 2>&1; then
    die "selftest: unknown flag should fail"
  fi
  local listed
  listed="$(bash "$self" --list)"
  for name in "${GEN_NAMES[@]}"; do
    grep -qxF "$name" <<<"$listed" || die "selftest: --list missing $name"
    grep -qE "^[[:space:]]+${name}\)" "$self" || die "selftest: gen_cmd missing arm for $name"
  done
  for py_rel in scripts/gen/widget_icons.py scripts/gen/literata_atlas.py scripts/gen/display_atlases.py scripts/gen/build_chapter_map.sh; do
    [ -f "$ROOT/$py_rel" ] || die "selftest: referenced generator missing: $py_rel"
  done
  echo "check_regen_drift.sh --selftest: PASS (${#GEN_NAMES[@]} generators verified)"
  exit 0
}

case "${1:-}" in
  --list)
    printf '%s\n' "${GEN_NAMES[@]}"
    exit 0
    ;;
  --selftest)
    run_selftest
    ;;
  --only)
    shift
    [ "$#" -gt 0 ] || die "--only requires at least one generator name"
    GEN_NAMES=("$@")
    ;;
  "" | --) ;;
  *) die "usage: check_regen_drift.sh [--only NAME ...|--list|--selftest]" ;;
esac

needs_locked_python=0
for name in "${GEN_NAMES[@]}"; do
  case "$name" in
    widget_icons | literata_atlas | display_atlases | rabook_parity)
      needs_locked_python=1
      ;;
  esac
done

python_bin="python3"
if [[ -n "${RA8_TOOL_VENV:-}" ]]; then
  python_bin="$(/usr/bin/python3 -I "$SCRIPT_DIR/../dev/managed_python_env.py" verify \
    --env "${RA8_TOOL_VENV%/}" --pyproject "$ROOT/pyproject.toml" \
    --lock "$ROOT/uv.lock" --group ci --print-bin 2>/dev/null)" ||
    die "RA8_TOOL_VENV=$RA8_TOOL_VENV does not verify against pyproject.toml/uv.lock"
elif [[ -x "$ROOT/.venv/bin/python3" ]]; then
  python_bin="$ROOT/.venv/bin/python3"
elif [[ "$needs_locked_python" -eq 1 ]]; then
  die "no locked Python environment found. Run scripts/dev/setup_python.sh (or set RA8_TOOL_VENV). Refusing to run Pillow generators on a bare interpreter."
fi

work="$(mktemp -d "${TMPDIR:-/tmp}/regen-drift.XXXXXX")"
cleanup() {
  git worktree remove --force "$work/wt" >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap cleanup EXIT

(cd "$ROOT/tools/ra8_gen" && "${RA8_ZIG:-zig}" build --prefix "$work/prefix" >/dev/null) ||
  die "failed to build native Zig generator tools/ra8_gen"
RA8_GEN_BIN="$work/prefix/bin/ra8_gen"

gen_cmd() {
  case "$1" in
    pinouts) "$RA8_GEN_BIN" pinouts ;;
    widget_icons) "$python_bin" scripts/gen/widget_icons.py ;;
    literata_atlas) "$python_bin" scripts/gen/literata_atlas.py ;;
    bluenoise_mask) "$RA8_GEN_BIN" bluenoise-mask ;;
    chapter_map) RA8_GEN_BIN="$RA8_GEN_BIN" bash scripts/gen/build_chapter_map.sh ;;
    comic_fixture)
      "$RA8_GEN_BIN" comic-fixture
      "${RA8_ZIG:-zig}" fmt examples/ek_ra8d2/hw_pending/ereader_comic/src/comic_pages_fixture.zig
      ;;
    comic_large_fixture)
      "$RA8_GEN_BIN" comic-large-fixture
      "${RA8_ZIG:-zig}" fmt examples/ek_ra8d2/hw_pending/ereader_comic/src/comic_large_fixture.zig
      ;;
    manga_fixture) "$RA8_GEN_BIN" manga-fixture ;;
    unarch_xz_fixture) "$RA8_GEN_BIN" unarch-xz-fixture ;;
    rabook_gray8_fixture) "$RA8_GEN_BIN" rabook-gray8 ;;
    driver_status) "$RA8_GEN_BIN" driver-status ;;
    sbom_check) "$RA8_GEN_BIN" sbom --check ;;
    rabook_parity)
      fixture_dir="apps/shared_libs/fw_rabook_compile/tests"
      bin_dir="apps/shared_libs/fw_rabook_compile/tests/fixtures"
      m33_fixture="examples/ek_ra8d2/hw_validated/hil/compile_on_m33/src/parity_fixture.zig"
      "$RA8_GEN_BIN" rabook-parity \
        tests/fixtures/rabook_parity \
        "$bin_dir" \
        "$m33_fixture"
      "$RA8_GEN_BIN" rabook-parity --realbook \
        tests/fixtures/rabook_realbook \
        "$bin_dir"
      "$RA8_GEN_BIN" rabook-parity --downscale \
        "$fixture_dir/rabook_downscale_parity_fixture.zig"
      "$RA8_GEN_BIN" rabook-parity --color \
        "$fixture_dir/rabook_color_parity_fixture.zig"
      "${RA8_ZIG:-zig}" fmt \
        "$m33_fixture" \
        "$fixture_dir/rabook_downscale_parity_fixture.zig" \
        "$fixture_dir/rabook_color_parity_fixture.zig"
      ;;
    display_atlases) "$python_bin" scripts/gen/display_atlases.py ;;
    *) die "unknown generator $1" ;;
  esac
}

git -C "$ROOT" worktree add --detach "$work/wt" HEAD >/dev/null || die "could not create the throwaway worktree"

drift_total=0
fail_total=0
for name in "${GEN_NAMES[@]}"; do
  git -C "$work/wt" reset -q --hard HEAD
  git -C "$work/wt" clean -qfd
  if ! (cd "$work/wt" && gen_cmd "$name") >"$work/$name.log" 2>&1; then
    echo "FAIL   $name (generator exited nonzero):"
    tail -n 6 "$work/$name.log" | sed 's/^/         /'
    fail_total=$((fail_total + 1))
    continue
  fi
  status="$(git -C "$work/wt" status --porcelain)"
  if [[ -z "$status" ]]; then
    echo "PASS   $name"
  else
    echo "DRIFT  $name -- regeneration differs from the committed output:"
    printf '%s\n' "$status" | sed 's/^/         /'
    drift_total=$((drift_total + 1))
  fi
done

echo "regen-drift: $drift_total drifting, $fail_total failed, $((${#GEN_NAMES[@]} - drift_total - fail_total)) byte-identical of ${#GEN_NAMES[@]} generators"
[[ $drift_total -eq 0 && $fail_total -eq 0 ]]
