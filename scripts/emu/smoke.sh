#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# scripts/emu/smoke.sh -- boot each display/peripheral example on the board
# emulator and assert it runs to its budget without faulting.
#
# For every app it builds the firmware .elf and runs tools/ra8_emulator headlessly,
# checking that no fault / BKPT occurred, the run finished cleanly, and the final
# PC is not parked in a halt loop. For display apps in $render_assert_apps it
# also captures panel frames via --frames-out and checks distinct pixel colors
# (and matches tests/golden/ereader_chrome for ereader_ui).
#
#   scripts/emu/smoke.sh                 # default curated apps
#   scripts/emu/smoke.sh blink lcd_draw_x  # explicit app list
#
set -euo pipefail
export LC_ALL=C

ROOT="$(git rev-parse --show-toplevel)"
cd "$ROOT"
# shellcheck disable=SC2034  # documented in sibling sourced headers
emu_dir="$ROOT/tools/ra8_emulator"

# shellcheck source=scripts/lib/parallelism.sh
. "$ROOT/scripts/lib/parallelism.sh"

# shellcheck source=scripts/emu/smoke_assert.sh
. "$ROOT/scripts/emu/smoke_assert.sh"
# shellcheck source=scripts/emu/emu_fixtures.sh
. "$ROOT/scripts/emu/emu_fixtures.sh"
# shellcheck source=scripts/emu/smoke_apps.sh
. "$ROOT/scripts/emu/smoke_apps.sh"
# shellcheck source=scripts/emu/smoke_run.sh
. "$ROOT/scripts/emu/smoke_run.sh"

smoke_current_app=""
smoke_abort_guard() {
  local rc=$?
  if [ -n "$smoke_current_app" ]; then
    printf '\n'
    echo "NO VERDICT for '$smoke_current_app' -- the runner exited (status $rc) without"
    if [ "$rc" -eq 0 ]; then
      echo "  producing a result line. Status 0 usually means the runner was killed from"
      echo "  outside (an outer 'timeout' cap or a signal), not an internal abort:"
      echo "  check the cap that wrapped this run before reading it as a runner defect."
    else
      echo "  producing a result line. A nonzero status points at an internal abort:"
      echo "  a helper leaked a conditional's status and 'set -e' aborted mid-app."
    fi
    echo "  Run 'scripts/emu/smoke.sh --selftest' -- it asserts this class."
  fi
  return 0
}

# shellcheck disable=SC2329  # invoked by the EXIT trap installed below and by --selftest.
smoke_cleanup() {
  smoke_abort_guard
  if [ -n "${sd_image:-}" ]; then rm -f "$sd_image"; fi
  if [ -n "${book_sd_image:-}" ]; then rm -f "$book_sd_image"; fi
  if [ -n "${msc_sd_image:-}" ]; then rm -f "$msc_sd_image"; fi
  if [ -n "${button_sw1_script:-}" ]; then rm -f "$button_sw1_script"; fi
  return 0
}

smoke_validate_target() {
  case "${1:-}" in
    ek-ra8d2 | fpb-ra8e1 | fpb-ra4t1 | ra8p1) return 0 ;;
    *) return 2 ;;
  esac
}

smoke_run_ra8p1_banner_app() {
  local app_name="$1" elf_path="$2" expect="$3" neg="$4"
  local out
  smoke_current_app="$app_name"
  if [ "${smoke_skip_build:-0}" -ne 1 ]; then
    just apps::build "$app_name" </dev/null >/dev/null
  fi
  if [ ! -f "$elf_path" ]; then
    echo "FATAL: expected ELF missing for ra8p1: $elf_path" >&2
    return 1
  fi
  printf '  %-24s ' "$app_name"
  out="$("$emu" "$elf_path" --part ra8p1 --console --until "$expect" --ms 5000 </dev/null 2>&1 || true)"
  if grep -qE "$SMOKE_ANY_FAULT_RE" <<<"$out"; then
    echo "FAULT (ra8p1)"
    printf '%s\n' "$out" >&2
    return 1
  elif [ -n "$neg" ] && grep -qE "$neg" <<<"$out"; then
    echo "FAIL (ra8p1: matched negative pattern '$neg')"
    printf '%s\n' "$out" >&2
    return 1
  elif grep -qF "$expect" <<<"$out"; then
    echo "OK (--part ra8p1, uart: '$expect')"
    smoke_current_app=""
    return 0
  else
    echo "FAIL (ra8p1: missing expected UART '$expect')"
    printf '%s\n' "$out" >&2
    return 1
  fi
}

smoke_resolve_elf() {
  local app_dir="$1" app_name="$2"
  if [ -f "$ROOT/zig-out/arm/${app_name}.elf" ]; then
    printf '%s\n' "$ROOT/zig-out/arm/${app_name}.elf"
  else
    printf '%s\n' "${app_dir}/build/${app_name}.elf"
  fi
}

smoke_run_ra8p1_probe_app() {
  local app_name="$1" elf_path="$2" sym="$3" min_val="$4"
  local out val
  smoke_current_app="$app_name"
  if [ "${smoke_skip_build:-0}" -ne 1 ]; then
    just apps::build "$app_name" </dev/null >/dev/null
  fi
  if [ ! -f "$elf_path" ]; then
    echo "FATAL: expected ELF missing for ra8p1: $elf_path" >&2
    return 1
  fi
  printf '  %-24s ' "$app_name"
  out="$("$emu" "$elf_path" --part ra8p1 --dump-sym "$sym" --stop-sym "$sym" "$min_val" --ms 5000 </dev/null 2>&1 || true)"
  if grep -qE "$SMOKE_ANY_FAULT_RE" <<<"$out"; then
    echo "FAULT (ra8p1)"
    printf '%s\n' "$out" >&2
    return 1
  fi
  val="$(sed -n "s/.*dump-sym[[:space:]]*: ${sym} @0x[0-9A-Fa-f]* = \([0-9][0-9]*\) .*/\1/p" <<<"$out" | head -1)"
  if [ -n "$val" ] && [ "$val" -ge "$min_val" ]; then
    echo "OK (--part ra8p1, ${sym}=${val}>=${min_val})"
    smoke_current_app=""
    return 0
  else
    echo "FAIL (ra8p1: ${sym}=${val:-unset} < ${min_val})"
    printf '%s\n' "$out" >&2
    return 1
  fi
}

smoke_run_single_target() {
  local target="$1" app_spec="$2" elf_path="$3" expected_cpuid="$4"
  local app_name="${app_spec##*::}" out
  smoke_current_app="$app_name"
  if [ "${smoke_skip_build:-0}" -ne 1 ]; then
    just apps::build "$app_spec" </dev/null >/dev/null
  fi
  if [ ! -f "$elf_path" ]; then
    echo "FATAL: expected ELF missing for $target: $elf_path" >&2
    return 1
  fi
  printf '  %-24s ' "$app_name"
  out="$("$emu" "$elf_path" --part "$target" --console --until "${app_name}: tick=3" --ms 3000 </dev/null 2>&1 || true)"
  if grep -qE "$SMOKE_ANY_FAULT_RE" <<<"$out"; then
    echo "FAULT ($target)"
    printf '%s
' "$out" >&2
    return 1
  elif grep -qF "cpuid=${expected_cpuid}" <<<"$out" && grep -qF "${app_name}: tick=3" <<<"$out"; then
    echo "OK (--part $target, uart: 'cpuid=${expected_cpuid} tick=3')"
    smoke_current_app=""
    return 0
  else
    echo "FAIL ($target: missing expected UART cpuid=${expected_cpuid} / tick=3)"
    printf '%s
' "$out" >&2
    return 1
  fi
}

# --selftest: prove the gate is WIRED before trusting a green run.
if [ "${1:-}" = "--selftest" ]; then
  sel_fail=0
  defined="$(grep -ho '^smoke_verdict_[a-z0-9_]*' "$ROOT/scripts/emu/smoke_run.sh" | sort -u)"
  for fn in $defined; do
    hits=0
    for entry in "${SMOKE_CLASS_VERDICTS[@]}"; do
      [ "${entry##*:}" = "$fn" ] && hits=$((hits + 1))
    done
    grep -q "\b$fn\b" <<<"$(grep -v '^smoke_verdict_' "$ROOT/scripts/emu/smoke_run.sh")" &&
      hits=$((hits + 1))
    if [ "$hits" -eq 0 ]; then
      echo "  FAIL $fn is defined but nothing dispatches to it -- its app class is unasserted"
      sel_fail=1
    fi
  done
  for entry in "${SMOKE_CLASS_VERDICTS[@]}"; do
    cls="${entry%%:*}"
    fn="${entry##*:}"
    if [ -z "${!cls:-}" ]; then
      echo "  FAIL class list \$$cls is empty or unset -- $fn can never run"
      sel_fail=1
    fi
    if ! grep -q "^$fn() {" "$ROOT/scripts/emu/smoke_run.sh"; then
      echo "  FAIL $cls dispatches to $fn, which is not defined"
      sel_fail=1
    fi
  done
  SMOKE_CLASS_VERDICTS+=("ra8_no_such_apps:smoke_verdict_dualcore_itm")
  if [ -n "${ra8_no_such_apps:-}" ]; then
    echo "  FAIL selftest fixture is not synthetic"
    sel_fail=1
  fi
  probe=0
  for entry in "${SMOKE_CLASS_VERDICTS[@]}"; do
    cls="${entry%%:*}"
    [ -z "${!cls:-}" ] && probe=1
  done
  if [ "$probe" -ne 1 ]; then
    echo "  FAIL the empty-class check does not fire on a synthetic empty class"
    sel_fail=1
  fi
  unset 'SMOKE_CLASS_VERDICTS[${#SMOKE_CLASS_VERDICTS[@]}-1]'

  probe_rc=0
  (
    emu=/bin/echo
    elf=""
    extra=()
    uart_expect() { echo "a-banner-no-run-will-ever-print"; }
    periodic_tick_apps=""
    set +e
    smoke_capture_run "probe_app" >/dev/null 2>&1
    exit $?
  ) || probe_rc=$?
  if [ "$probe_rc" -ne 0 ]; then
    echo "  FAIL smoke_capture_run returned $probe_rc when the banner did not match;"
    echo "       behind a function boundary that aborts the caller mid-line."
    sel_fail=1
  fi

  guard_out="$(
    smoke_current_app="probe_app"
    smoke_abort_guard 2>&1 || true
  )"
  case "$guard_out" in
    *"NO VERDICT for 'probe_app'"*) ;;
    *)
      echo "  FAIL the abort guard did not name the in-flight app. Got: '$guard_out'"
      sel_fail=1
      ;;
  esac
  quiet_out="$(
    smoke_current_app=""
    smoke_abort_guard 2>&1 || true
  )"
  if [ -n "$quiet_out" ]; then
    echo "  FAIL the abort guard fired with no app in flight: '$quiet_out'"
    sel_fail=1
  fi

  # Drive the whole extra-args path: emu_extra_args() must reach $emu argv.
  args_out="$(
    set +e
    probe_dir="$(mktemp -d)"
    fake_just="$probe_dir/just"
    printf '%s\n' '#!/bin/sh' 'exit 0' >"$fake_just"
    chmod +x "$fake_just"
    export RA8_JUST="$fake_just"
    mkdir -p "$probe_dir/build"
    : >"$probe_dir/build/probe_app.elf"
    smoke_app_dir() { echo "$probe_dir"; }
    emu_extra_args() { printf -- '--ra8-selftest-sentinel 7'; }
    uart_expect() { echo ""; }
    periodic_tick_apps=""
    emu=/bin/echo
    smoke_build_app "probe_app" >/dev/null 2>&1
    smoke_capture_run "probe_app" >/dev/null 2>&1
    rm -rf "$probe_dir"
    printf '%s' "$out"
  )"
  case "$args_out" in
    *"--ra8-selftest-sentinel 7"*) ;;
    *)
      echo "  FAIL emu_extra_args output never reached the emulator argv."
      echo "       Got argv: '$args_out'"
      sel_fail=1
      ;;
  esac

  ov_apps="$(awk '/^uart_expect_override\(\)/{f=1} f&&/^}/{f=0} f' \
    "$ROOT/scripts/emu/smoke_apps.sh" |
    grep -oE '^[[:space:]]+[a-z0-9_]+\)' | tr -d ' )')"
  if [ -z "$ov_apps" ]; then
    echo "  FAIL uart_expect_override has no parsable entries"
    sel_fail=1
  fi
  for sapp in $ov_apps; do
    sov="$(uart_expect_override "$sapp")"
    she="$(uart_expect_from_hil_conf "$sapp")"
    if [ -z "$sov" ]; then
      echo "  FAIL override '$sapp' parsed from the table returns no value"
      sel_fail=1
    elif [ -z "$she" ]; then
      echo "  FAIL override '$sapp' has no hil.conf HIL_EXPECT to diverge FROM"
      sel_fail=1
    elif uart_override_is_stale "$sov" "$she"; then
      echo "  FAIL override '$sapp' has CONVERGED with hil.conf (emulator=hil='$sov')."
      sel_fail=1
    fi
  done
  if ! uart_override_is_stale "same banner" "same banner"; then
    echo "  FAIL uart_override_is_stale did not flag a converged (equal) override"
    sel_fail=1
  fi
  if uart_override_is_stale "emulator-only banner" "bench banner"; then
    echo "  FAIL uart_override_is_stale flagged a genuinely divergent override"
    sel_fail=1
  fi

  for sapp in $uart_banner_apps; do
    if [ -z "$(uart_expect_from_hil_conf "$sapp")" ]; then
      echo "  FAIL banner app '$sapp' has no hil.conf HIL_EXPECT"
      sel_fail=1
    fi
  done

  cleanup_rc=0
  (
    set -euo pipefail
    trap smoke_cleanup EXIT
    exit 0
  ) || cleanup_rc=$?
  if [ "$cleanup_rc" -ne 0 ]; then
    echo "  FAIL EXIT trap cleanup returned $cleanup_rc when fixture paths are empty"
    sel_fail=1
  fi

  for t in ek-ra8d2 fpb-ra8e1 fpb-ra4t1 ra8p1; do
    if ! smoke_validate_target "$t" 2>/dev/null; then
      echo "  FAIL smoke_validate_target rejected valid target '$t'"
      sel_fail=1
    fi
  done
  if smoke_validate_target "no-such-board" 2>/dev/null; then
    echo "  FAIL smoke_validate_target accepted invalid target 'no-such-board'"
    sel_fail=1
  fi

  skip_build_ok=0
  (
    set +e
    probe_dir="$(mktemp -d)"
    mkdir -p "$probe_dir/build"
    : >"$probe_dir/build/probe_app.elf"
    smoke_app_dir() { echo "$probe_dir"; }
    emu_extra_args() { echo ""; }
    smoke_skip_build=1
    RA8_JUST=/bin/false smoke_build_app "probe_app" >/dev/null 2>&1
    rc=$?
    rm -rf "$probe_dir"
    exit "$rc"
  ) && skip_build_ok=1
  if [ "$skip_build_ok" -ne 1 ]; then
    echo "  FAIL --skip-build rebuilt or rejected a prebuilt ELF"
    sel_fail=1
  fi

  skip_missing_rc=0
  (
    set +e
    probe_dir="$(mktemp -d)"
    smoke_app_dir() { echo "$probe_dir"; }
    emu_extra_args() { echo ""; }
    smoke_skip_build=1
    RA8_JUST=/bin/false smoke_build_app "probe_app" >/dev/null 2>&1
    rc=$?
    rm -rf "$probe_dir"
    exit "$rc"
  ) || skip_missing_rc=$?
  if [ "$skip_missing_rc" -eq 0 ]; then
    echo "  FAIL --skip-build accepted a missing prebuilt ELF"
    sel_fail=1
  fi

  skip_dc_marker="$(mktemp)"
  rm -f "$skip_dc_marker"
  skip_dc_ok=0
  (
    set +e
    probe_dir="$(mktemp -d)"
    fake_just="$probe_dir/just"
    cat >"$fake_just" <<EOF
#!/bin/sh
: >"$skip_dc_marker"
mkdir -p "$probe_dir/build"
: >"$probe_dir/build/probe_app.elf"
exit 0
EOF
    chmod +x "$fake_just"
    mkdir -p "$probe_dir/build"
    : >"$probe_dir/build/probe_app.elf"
    smoke_app_dir() { echo "$probe_dir"; }
    emu_extra_args() { echo ""; }
    dualcore_itm_apps="probe_app"
    smoke_skip_build=1
    RA8_JUST="$fake_just" smoke_build_app "probe_app" >/dev/null 2>&1
    rc=$?
    rm -rf "$probe_dir"
    exit "$rc"
  ) && [ -f "$skip_dc_marker" ] && skip_dc_ok=1
  rm -f "$skip_dc_marker"
  if [ "$skip_dc_ok" -ne 1 ]; then
    echo "  FAIL --skip-build did not rebuild dualcore_itm_apps in Debug"
    sel_fail=1
  fi

  if [ "$sel_fail" -ne 0 ]; then
    echo "smoke.sh: --selftest FAILED"
    exit 1
  fi
  echo "smoke.sh: --selftest OK ($(wc -w <<<"$defined") verdict function(s) all dispatched;" \
    "${#SMOKE_CLASS_VERDICTS[@]} class(es) all non-empty and defined; empty-class check fires;" \
    "$(wc -w <<<"$ov_apps") override(s) non-stale;" \
    "$(wc -w <<<"$uart_banner_apps") banner app(s) resolve to a hil.conf HIL_EXPECT)"
  exit 0
fi

smoke_skip_build=0
smoke_target="ek-ra8d2"
parsed_apps=()
while [ "$#" -gt 0 ]; do
  case "$1" in
    --skip-build)
      smoke_skip_build=1
      shift
      ;;
    --target)
      if [ "$#" -lt 2 ]; then
        echo "FATAL: --target requires an argument (ek-ra8d2|fpb-ra8e1|fpb-ra4t1|ra8p1)" >&2
        exit 2
      fi
      smoke_target="$2"
      shift 2
      ;;
    --target=*)
      smoke_target="${1#--target=}"
      shift
      ;;
    -*)
      echo "FATAL: unknown option '$1'" >&2
      exit 2
      ;;
    *)
      parsed_apps+=("$1")
      shift
      ;;
  esac
done
if ! smoke_validate_target "$smoke_target"; then
  echo "FATAL: unsupported --target '$smoke_target' (expected ek-ra8d2|fpb-ra8e1|fpb-ra4t1|ra8p1)" >&2
  exit 2
fi
apps=("${parsed_apps[@]}")
if [ "${#apps[@]}" -eq 0 ]; then
  apps=(blink lcd_color_cycle display_pal_animation ereader_ui
    ereader_chrome ereader_image ereader_link ereader_align ereader_table
    reflow_content ereader_input bscan_selftest keyboard touch_demo
    uart_hello gpt_irq_demo ssie_audio_loop crc_demo doc_demo
    canfd_loopback imu_lsm6dso_demo smbus_demo battery_monitor_demo gpio_input_demo
    adc_b_demo agt_periodic dma_memcopy_demo rtc_alarm elc_event_demo
    timer_capture_demo drw_fill_demo drw_blend_demo dtc_transfer_demo
    cac_accuracy_demo lvd_monitor_demo pdg_delay_demo
    dotf_selftest_demo ecc_monitor_demo mem_ecc_fault_demo
    bkup_survival_demo reset_cause_demo wdt_reset_recovery_demo
    lpm_idle_demo lpm_deep_sleep_demo lpm_periodic_idle
    ereader_cover ereader_svg ereader_imgfmt ereader_jpeg ereader_longstrip
    ereader_zoom
    epub_parse epub_stress widget_app widget_app_demo glcdc_render
    acmphs_compare can_classic_loopback canfd_filter_demo dac_b_demo dac_waveform
    gpt_capture_input gpt_dma_demo gpt_one_shot_demo gpt_pwm_demo gpt_three_phase_demo
    i2c_loopback flash_journal eth_loopback eth_gptp_timestamp_demo
    clock_check crypto_aes_demo
    compile_on_m33 dualcore_background_m33 dualcore_mailbox
    import_reader i3c_i2c_peripheral_demo epaper_refresh modem_at_demo)
else
  resolved_apps=()
  for app_selector in "${apps[@]}"; do
    app_name="$(python3 scripts/dev/ra8_apps.py name "$app_selector")" || {
      echo "FATAL: unknown or ambiguous app '$app_selector'" >&2
      exit 2
    }
    resolved_apps+=("$app_name")
  done
  apps=("${resolved_apps[@]}")
fi

# The gate calls bare `zig` and `arm-none-eabi-nm`, and the app builds configure
# through cmake/toolchain-ra8d2.cmake. On the runner and in the devcontainer all
# of it is on PATH; on a dev box it often lives in user-space installs instead
# (the Arm toolchain under ~/opt, a zig distribution beside an older one,
# cmake/just/ninja in ~/.local/bin). Discover and export it here -- RA8_ZIG and
# RA8_ARM_TOOLCHAIN_BIN keep their documented precedence -- so a local smoke
# run needs no hand-built PATH and no sudo.
# shellcheck source=scripts/builders/find_tools.sh
. "$ROOT/scripts/builders/find_tools.sh"
ra8_find_tools_activate

if [ -n "${RA8_EMULATOR:-}" ]; then
  emu="$RA8_EMULATOR"
  echo "ra8_emulator smoke: using prebuilt RA8_EMULATOR -> $emu"
else
  emu="$("$ROOT/scripts/emu/resolve_emulator.sh")"
  export RA8_EMULATOR="$emu"
  echo "ra8_emulator smoke: resolved RA8_EMULATOR -> $emu"
fi
if [ ! -x "$emu" ]; then
  echo "FATAL: ra8_emulator binary missing or not executable: $emu" >&2
  exit 1
fi

button_sw1_script=""
trap smoke_cleanup EXIT

for app in "${apps[@]}"; do
  case " $button_apps " in
    *" $app "*)
      button_sw1_script="$(mktemp -t ra8_sw1.XXXXXX)"
      printf 'sw1 down\n' >"$button_sw1_script"
      break
      ;;
  esac
done

for app in "${apps[@]}"; do
  case " $sd_apps " in
    *" $app "*)
      build_sd_image
      break
      ;;
  esac
done

for app in "${apps[@]}"; do
  case " $import_reader_apps " in
    *" $app "*)
      build_book_sd_image
      break
      ;;
  esac
done

for app in "${apps[@]}"; do
  case " $usb_msc_sd_apps " in
    *" $app "*)
      build_msc_sd_image
      break
      ;;
  esac
done

fail=0

if [ "$smoke_target" != "ek-ra8d2" ]; then
  trap smoke_cleanup EXIT
  case "$smoke_target" in
    fpb-ra8e1)
      smoke_run_single_target "fpb-ra8e1" "fpb_ra8e1::blink_fpb_ra8e1"         "$(smoke_resolve_elf "$ROOT/examples/fpb_ra8e1/blink_fpb_ra8e1" "blink_fpb_ra8e1")" "0x410fd232" || fail=1
      ;;
    fpb-ra4t1)
      smoke_run_single_target "fpb-ra4t1" "fpb_ra4t1::blink_fpb_ra4t1"         "$(smoke_resolve_elf "$ROOT/examples/fpb_ra4t1/blink_fpb_ra4t1" "blink_fpb_ra4t1")" "0x410fd214" || fail=1
      ;;
    ra8p1)
      smoke_run_ra8p1_probe_app "blink_ra8p1" "$(smoke_resolve_elf "$ROOT/examples/ra8p1_foundation/blink_ra8p1" "blink_ra8p1")" "g_blink_ra8p1_tick" 5 || fail=1
      smoke_run_ra8p1_banner_app "npu_smoke" "$(smoke_resolve_elf "$ROOT/examples/ra8p1_foundation/npu_smoke" "npu_smoke")" "verdict=PASS" "verdict=FAIL|id=0xFFFFFFFF|HardFault" || fail=1
      smoke_run_ra8p1_banner_app "npu_vela" "$(smoke_resolve_elf "$ROOT/examples/ra8p1_foundation/npu_vela" "npu_vela")" "verdict=PASS" "verdict=FAIL|id=0xFFFFFFFF|HardFault" || fail=1
      smoke_run_ra8p1_banner_app "npu_infer" "$(smoke_resolve_elf "$ROOT/examples/ra8p1_foundation/npu_infer" "npu_infer")" "verdict=PASS" "verdict=FAIL|tflm=FAIL|irq=FAIL|id=0xFFFFFFFF|HardFault" || fail=1
      smoke_run_ra8p1_banner_app "npu_vela_conv" "$(smoke_resolve_elf "$ROOT/examples/ra8p1_foundation/npu_vela_conv" "npu_vela_conv")" "npu_vela_conv: PASS" "npu_vela_conv: FAIL|HardFault" || fail=1
      smoke_run_ra8p1_banner_app "npu_mve_e2e" "$(smoke_resolve_elf "$ROOT/examples/ra8p1_foundation/npu_mve_e2e" "npu_mve_e2e")" "verdict=PASS" "verdict=FAIL|mve=FAIL|npu=FAIL|id=0xFFFFFFFF|HardFault" || fail=1
      ;;
  esac
  if [ "$fail" -ne 0 ]; then
    echo "ra8_emulator smoke ($smoke_target): FAILED" >&2
    exit 1
  fi
  echo "ra8_emulator smoke ($smoke_target): ALL PASS"
  exit 0
fi

for app in "${apps[@]}"; do
  smoke_current_app="$app"
  smoke_run_app "$app"
  smoke_current_app=""
done

# Battery nag threshold assertions (ra8_batt policy): 15% must raise LOW and
# 8% must raise CRITICAL; default 72% above proves healthy level does not nag.
case " ${apps[*]} " in
  *" battery_monitor_demo "*)
    belf="$(smoke_resolve_elf "$(smoke_app_dir battery_monitor_demo)" "battery_monitor_demo")"
    printf '  %-24s ' "battery nag LOW"
    lout="$("$emu" "$belf" --console --click --battery 15 --until NAG --ms 5000 </dev/null 2>&1 || true)"
    if grep -q "NAG LOW soc=15%" <<<"$lout"; then
      echo "OK (--click --battery 15 -> NAG LOW)"
    else
      echo "NAG FAIL (15% did not raise LOW)"
      fail=1
    fi
    printf '  %-24s ' "battery nag CRITICAL"
    cout="$("$emu" "$belf" --console --click --battery 8 --until NAG --ms 5000 </dev/null 2>&1 || true)"
    if grep -q "NAG CRITICAL soc=8%" <<<"$cout"; then
      echo "OK (--click --battery 8 -> NAG CRITICAL)"
    else
      echo "NAG FAIL (8% did not raise CRITICAL)"
      fail=1
    fi
    ;;
esac

if [ "$fail" -eq 0 ]; then
  echo "ra8_emulator smoke: ALL PASS"
  exit 0
fi
echo "ra8_emulator smoke: FAILURES"
exit 1
