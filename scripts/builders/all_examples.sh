#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# scripts/builders/all_examples.sh -- build every firmware configuration.
#
# Reads the canonical application/configuration matrix from ra8_apps.py,
# invokes `just apps::build <configuration>` from the repo root, captures
# pass/fail per configuration, prints a summary, and fails on any error.
#
# Usage:
#   bash scripts/builders/all_examples.sh
#   bash scripts/builders/all_examples.sh --selected app1 app2 ...
#   printf '%s\0' app1 app2 | bash scripts/builders/all_examples.sh --selected0
#   bash scripts/builders/all_examples.sh --selftest
#
#

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

# ra8_max_jobs -- the ONE canonical bounded-parallelism width. The
# across-app worker pool below defaults to it so this canonical cross-build
# does not grab every core when it shares the box with other gate jobs.
# shellcheck source=scripts/lib/parallelism.sh
. "$REPO_ROOT/scripts/lib/parallelism.sh"
# shellcheck source=scripts/builders/lib/app_batch.sh
. "$REPO_ROOT/scripts/builders/lib/app_batch.sh"

cd "$REPO_ROOT" || exit 1

selected_mode=0
case "${1:-}" in
  --selftest)
    [[ $# -eq 1 ]] || {
      echo "usage: all_examples.sh [--selected <name>...|--selected0|--selftest]" >&2
      exit 2
    }
    ra8_app_batch_selftest "$REPO_ROOT/scripts/dev/ra8_apps.py"
    exit $?
    ;;
  --selected)
    [[ $# -ge 2 ]] || {
      echo "usage: all_examples.sh --selected <name> [<name>...]" >&2
      exit 2
    }
    selected_mode=1
    shift
    ra8_app_batch_set_argv "$@"
    ra8_app_batch_resolve "$REPO_ROOT/scripts/dev/ra8_apps.py" || exit $?
    ra8_app_batch_require_census \
      "${#RA8_APP_BATCH_ITEMS[@]}" "${RA8_SELECTED_APP_FLOOR:-1}" || exit $?
    ;;
  --selected0)
    [[ $# -eq 1 ]] || {
      echo "usage: all_examples.sh [--selected <name>...|--selected0|--selftest]" >&2
      exit 2
    }
    selected_mode=1
    ra8_app_batch_read_nul || exit $?
    ra8_app_batch_resolve "$REPO_ROOT/scripts/dev/ra8_apps.py" || exit $?
    ra8_app_batch_require_census \
      "${#RA8_APP_BATCH_ITEMS[@]}" "${RA8_SELECTED_APP_FLOOR:-1}" || exit $?
    ;;
  '') ;;
  *)
    echo "usage: all_examples.sh [--selected <name>...|--selected0|--selftest]" >&2
    exit 2
    ;;
esac

# ereader_shelf includes a generated baked-book-library header (library.h): the
# full version (real .rabook blobs + cover thumbnails) is produced from the
# Git-LFS e-reader content library .epub sources by
# tools/epub_compile/src/bake_library.py via
# `just tools::books`, and is gitignored as a build artifact. A fresh checkout has
# none, so the app fails to compile with "library.h: No such file or directory".
# For the cross-build we only need ereader_shelf to COMPILE, not to embed real
# books, and regenerating from LFS sources needs git-lfs + Pillow that CI lacks.
# So emit a 0-book stub (with the same struct/symbols) when the real header is
# absent; `just tools::books` still produces the full library for HIL / deployment.
need_shelf=1
if ((selected_mode)); then
  need_shelf=0
  for selected_app in "${RA8_APP_BATCH_ITEMS[@]}"; do
    [[ "$selected_app" == *"::ereader_shelf" ]] && need_shelf=1
  done
fi
shelf_lib="examples/ek_ra8d2/hil_needs_revalidation/ereader_shelf/inc/library.h"
if ((need_shelf)) && [ ! -f "$shelf_lib" ]; then
  echo "build_all: emitting a 0-book stub $shelf_lib (run 'just tools::books' for the full library)"
  cat >"$shelf_lib" <<'STUB'
/**
 * @file library.h
 * @generated build_all_examples.sh stub -- do not edit by hand.
 * @brief Stub baked book library (0 books) emitted by build_all_examples.sh.
 * @details ereader_shelf includes this generated header. The real version
 *          (full .rabook blobs + pre-decoded cover thumbnails) is produced by
 *          tools/epub_compile/src/bake_library.py via `just tools::books`. This
 *          0-book stub lets the
 *          app compile for the cross-build when the Git-LFS .epub sources and
 *          the book-compile tooling are unavailable; it loads books from the SD
 *          card at runtime instead.
 * @since Version 1.0.0
 */
#pragma once

#include <stdint.h>

/** @brief One openable baked book: compressed blob + cover thumbnail + metadata. */
typedef struct {
  const uint8_t* blob;    /**< RBKZ container start.            */
  uint32_t       len;     /**< Container length in bytes.       */
  const uint8_t* thumb;   /**< gray8 cover thumbnail, or NULL.  */
  uint16_t       thumb_w; /**< Thumbnail width in pixels.       */
  uint16_t       thumb_h; /**< Thumbnail height in pixels.      */
  const char*    title;   /**< Display title.                   */
  const char*    author;  /**< Display author.                  */
} library_book_t;

/** @brief Number of baked books: one empty placeholder in this compile stub. */
typedef enum : uint16_t {
  k_library_count = 1U, /**< Number of entries in k_library. */
} library_count_t;

/** @brief Baked book table; a single empty placeholder (cross-build is
 *         compile-only, so the null blob is never opened at runtime). */
static const library_book_t k_library[k_library_count] = {
    {nullptr, 0U, nullptr, 0U, 0U, "", ""},
};
STUB
fi

apps=()
if ((selected_mode)); then
  apps=("${RA8_APP_BATCH_ITEMS[@]}")
else
  # One authority defines what the execution matrix builds. The independent
  # structural union checker intentionally does not import this helper.
  while IFS= read -r -d '' config; do
    apps+=("$config")
  done < <(python3 "$REPO_ROOT/scripts/dev/ra8_apps.py" matrix --nul)
fi

if [ "${#apps[@]}" -eq 0 ]; then
  echo "error: the canonical firmware build matrix is empty" >&2
  exit 1
fi

# Sort the configurations alphabetically for stable output.
#
# LC_ALL=C is load-bearing, not cosmetic. Sharding (below) slices this list by
# index, so every shard must agree byte-for-byte on the ORDER or an app is
# built twice while another is never built at all -- and the union check would
# be the only thing standing between that and a green run. Locale-dependent
# collation across heterogeneous runners is exactly how that drift happens.
sorted_apps=()
while IFS= read -r line; do
  sorted_apps+=("$line")
done < <(printf '%s\n' "${apps[@]}" | LC_ALL=C sort)
apps=("${sorted_apps[@]}")

if ((selected_mode)); then
  LOG_DIR="$REPO_ROOT/build/build_selected_apps"
else
  LOG_DIR="$REPO_ROOT/build/build_all_examples"
fi
mkdir -p "$LOG_DIR"

# --- sharding -------------------------------------------------------------
# RA8_BUILD_SHARDS=N + RA8_BUILD_SHARD=K (1-based) build only this shard's
# slice. Both unset is the default and builds everything, so the local suite
# (`just quality::native`, `just build_all`) is bit-for-bit unchanged.
#
# The slice is a STRIDE (i % N == K-1), never a contiguous block. Per-app cost
# is wildly uneven -- the ~8 shared-archive-ineligible apps (TrustZone, RA8P1)
# compile all ~180 library sources from source while an eligible app compiles
# ~16 TUs -- and alphabetical order clusters related heavy apps together
# (threadx_*, usb_*, npu_*). A contiguous split would hand one shard most of
# the expensive apps; a stride interleaves them.
#
# The manifests written here are what the build-shard-union gate in ra8-ci
# (`tools/check_build_shard_union` in the ra8-ci repository) reads to PROVE the
# shards covered every app exactly once. A shard that silently built nothing
# leaves an empty manifest and fails that check rather than passing quietly.
shard_n="${RA8_BUILD_SHARDS:-1}"
shard_k="${RA8_BUILD_SHARD:-1}"
case "$shard_n" in
  '' | *[!0-9]*)
    echo "error: RA8_BUILD_SHARDS must be a positive integer, got '$shard_n'" >&2
    exit 1
    ;;
esac
case "$shard_k" in
  '' | *[!0-9]*)
    echo "error: RA8_BUILD_SHARD must be a positive integer, got '$shard_k'" >&2
    exit 1
    ;;
esac
if [ "$shard_n" -lt 1 ] || [ "$shard_k" -lt 1 ] || [ "$shard_k" -gt "$shard_n" ]; then
  echo "error: need 1 <= RA8_BUILD_SHARD ($shard_k) <= RA8_BUILD_SHARDS ($shard_n)" >&2
  exit 1
fi
if ((selected_mode)) && { [[ "$shard_n" -ne 1 ]] || [[ "$shard_k" -ne 1 ]]; }; then
  echo "error: selected-app builds cannot also be sharded" >&2
  exit 2
fi
# The full discovered set, written identically by every shard. The union
# checker re-derives the structure independently and cross-checks, so a shard
# cannot vouch for its own idea of what the tree contains.
if ((!selected_mode)); then
  SHARD_DIR="$LOG_DIR/.shard"
  mkdir -p "$SHARD_DIR"
  printf '%s\n' "${apps[@]}" >"$SHARD_DIR/all-configs.txt"
fi
if ((!selected_mode)) && [ "$shard_n" -gt 1 ]; then
  sharded=()
  for i in "${!apps[@]}"; do
    if [ "$((i % shard_n))" -eq "$((shard_k - 1))" ]; then
      sharded+=("${apps[$i]}")
    fi
  done
  if [ "${#sharded[@]}" -eq 0 ]; then
    echo "error: shard $shard_k/$shard_n selected 0 of ${#apps[@]} apps -- more" >&2
    echo "       shards than apps is a scheduling bug, not an empty build." >&2
    exit 1
  fi
  apps=("${sharded[@]}")
  echo "==> shard $shard_k/$shard_n: ${#apps[@]} of $(wc -l <"$SHARD_DIR/all-configs.txt" | tr -d ' ') configurations"
fi
if ((!selected_mode)); then
  printf '%s\n' "${apps[@]}" >"$SHARD_DIR/shard-${shard_k}-of-${shard_n}.txt"
fi

# Per-app exit codes are collected in a status directory: each worker writes
# $STATUS_DIR/<app> containing the app build's return code. Completion order
# under the parallel pool is nondeterministic, so the summary is reconstructed
# from these files and re-sorted alphabetically (same order as the serial run).
STATUS_DIR="$LOG_DIR/.status"
rm -rf "$STATUS_DIR"
mkdir -p "$STATUS_DIR"

# Worker pool size: one `just apps::build <app>` per worker, each build
# SINGLE-THREADED.
# The across-app pool is the only parallelism -- we deliberately do NOT also
# pass a per-app --parallel, which would oversubscribe (jobs x jobs). The pool
# width is the canonical bounded value (RA8_MAX_JOBS / CMAKE_BUILD_PARALLEL_LEVEL
# / nproc); MAX_JOBS is still honoured as this script's own explicit override.
MAX_JOBS="${MAX_JOBS:-$(ra8_max_jobs)}"
# Guard against a non-numeric / zero override.
case "$MAX_JOBS" in
  '' | *[!0-9]*) MAX_JOBS=1 ;;
esac
if [ "$MAX_JOBS" -lt 1 ]; then
  MAX_JOBS=1
fi

echo "==> Building ${#apps[@]} firmware configurations (pool: $MAX_JOBS parallel jobs)"
echo

# Build one app through the repository's authoritative Just recipe, tee the per-app log exactly
# as the serial version did, and record the exit code in the status directory.
# Runs in a subshell spawned by xargs, so it must re-derive its environment.
# shellcheck disable=SC2329  # exported and invoked by the bounded worker pool
build_one_app() {
  local record="$1" separator=$'\034' index app app_name log_file status_file rc
  index="${record%%"$separator"*}"
  app="${record#*"$separator"}"
  app_name="$(python3 "$REPO_ROOT/scripts/dev/ra8_apps.py" name "$app")" || return 2
  printf -v index '%04d' "$index"
  log_file="$LOG_DIR/${index}-${app_name}.log"
  status_file="$STATUS_DIR/$index"
  if /bin/bash -p "$REPO_ROOT/scripts/dev/run_just.sh" apps::build "$app" "$BUILD_TYPE" >"$log_file" 2>&1; then
    rc=0
  else
    rc=$?
  fi
  printf '%s\n' "$rc" >"$status_file"
  if [ "$rc" -eq 0 ]; then
    printf "  [build] %-40s ... PASS\n" "$app"
  else
    printf "  [build] %-40s ... FAIL (rc=%s, log: %s)\n" "$app" "$rc" "$log_file"
  fi
}
export -f build_one_app
BUILD_TYPE="${BUILD_TYPE:-RelWithDebInfo}"
export LOG_DIR STATUS_DIR REPO_ROOT BUILD_TYPE

# Pre-warm in-tree library zig-pkg directories FIRST (against normal
# ZIG_GLOBAL_CACHE_DIR, untouched by `zig fetch`), and THEN pre-warm CMake's
# root build.zig.zon tarballs into the isolated CMake Zig cache so `zig build`
# on `.lazy = true` GitHub archives never hits Zig 0.17 p/<hash>.tar.gz mismatches.
# RA8_PREWARM=1 enables serial pre-warming for large --selected/--selected0
# batches so concurrent workers never race on Zig package fetches.
if ((!selected_mode)) || [ "${RA8_PREWARM:-0}" = "1" ]; then
  zig_bin="${RA8_ZIG:-zig}"
  if ! command -v "$zig_bin" >/dev/null 2>&1; then
    # shellcheck source=scripts/builders/find_tools.sh
    . "$REPO_ROOT/scripts/builders/find_tools.sh"
    ra8_find_tools_activate
    zig_bin="${RA8_ZIG:-zig}"
  fi

  run_with_timeout() {
    local secs="$1"
    shift
    if command -v timeout >/dev/null 2>&1; then
      timeout --kill-after=15s "${secs}s" "$@"
    elif command -v gtimeout >/dev/null 2>&1; then
      gtimeout --kill-after=15s "${secs}s" "$@"
    else
      "$@"
    fi
  }

  echo "==> Pre-warming library zig-pkg trees and isolated CMake Zig cache (serial, pre-pool)"
  prewarm_dir="$LOG_DIR/.prewarm"
  rm -rf "$prewarm_dir"
  mkdir -p "$prewarm_dir"
  prewarm_attempts="${RA8_PREWARM_ATTEMPTS:-4}"
  prewarm_timeout_s="${RA8_PREWARM_TIMEOUT_S:-180}"
  for lib_rel in libs/if libs/ra8_c6link libs/ra8_fs libs/ra8_psa_crypto libs/ra8_tls; do
    if [ -f "$REPO_ROOT/$lib_rel/build.zig" ]; then
      lib_name="${lib_rel##*/}"
      prewarm_log="$LOG_DIR/prewarm-${lib_name}.log"
      prewarmed=0
      for ((attempt = 1; attempt <= prewarm_attempts; attempt++)); do
        echo "    pre-warming $lib_rel (attempt $attempt/$prewarm_attempts)"
        rm -rf "${prewarm_dir:?}/${lib_name:?}"
        if run_with_timeout "$prewarm_timeout_s" "$zig_bin" build \
          --build-file "$REPO_ROOT/$lib_rel/build.zig" \
          --prefix "$prewarm_dir/$lib_name" \
          --cache-dir "$prewarm_dir/$lib_name/.zig-cache" \
          -Dtarget=thumb-freestanding-eabihf \
          -Dcpu=cortex_m85+fp_armv8d16sp \
          -Doptimize=ReleaseSmall >"$prewarm_log" 2>&1; then
          prewarmed=1
          break
        else
          rc=$?
          echo "    pre-warm $lib_rel attempt $attempt/$prewarm_attempts failed (rc=$rc)" >&2
          tail -n 20 "$prewarm_log" >&2 || true
          if [ "$attempt" -lt "$prewarm_attempts" ]; then
            sleep $((attempt * 5))
          fi
        fi
      done
      if [ "$prewarmed" -ne 1 ]; then
        echo "error: failed to pre-warm $lib_rel after $prewarm_attempts attempts (log: $prewarm_log)" >&2
        tail -n 40 "$prewarm_log" >&2 || true
        exit 1
      fi
    fi
  done

  pkg_root="$REPO_ROOT/zig-pkg"
  cmake_zig_cache="$pkg_root/.cmake-zig-cache"
  mkdir -p "$cmake_zig_cache"
  cmake_fetch_attempts="${RA8_CMAKE_FETCH_ATTEMPTS:-4}"
  cmake_fetch_timeout_s="${RA8_CMAKE_FETCH_TIMEOUT_S:-120}"
  while IFS=$'\t' read -r pkg_name pkg_url pkg_hash; do
    pkg_dir="$pkg_root/$pkg_hash"
    if [ ! -d "$pkg_dir" ] && [ ! -e "$cmake_zig_cache/p/$pkg_hash" ] && [ ! -f "$cmake_zig_cache/p/$pkg_hash.tar.gz" ]; then
      fetched=0
      fetch_log="$LOG_DIR/prewarm-cmake-${pkg_name}.log"
      for ((attempt = 1; attempt <= cmake_fetch_attempts; attempt++)); do
        echo "    fetching $pkg_name ($pkg_hash) into isolated CMake cache (attempt $attempt/$cmake_fetch_attempts)"
        if command -v curl >/dev/null 2>&1 && [[ "$pkg_url" == *.tar.gz || "$pkg_url" == *.tgz ]]; then
          tmp_stage="$prewarm_dir/cmake-${pkg_name}-attempt-${attempt}"
          rm -rf "${tmp_stage:?}"
          mkdir -p "$tmp_stage/unpack"
          rc=0
          if curl -fsSL --connect-timeout 20 --max-time "$cmake_fetch_timeout_s" -o "$tmp_stage/pkg.tar.gz" "$pkg_url" >"$fetch_log" 2>&1 \
            && tar -xzf "$tmp_stage/pkg.tar.gz" -C "$tmp_stage/unpack" >>"$fetch_log" 2>&1; then
            mapfile -t top_entries < <(find "$tmp_stage/unpack" -mindepth 1 -maxdepth 1)
            if [ "${#top_entries[@]}" -eq 1 ] && [ -d "${top_entries[0]}" ]; then
              src_dir="${top_entries[0]}"
            else
              src_dir="$tmp_stage/unpack"
            fi
            got_hash="$(ZIG_GLOBAL_CACHE_DIR="$cmake_zig_cache" "$zig_bin" fetch "$src_dir" 2>>"$fetch_log")" || rc=$?
            if [ "$rc" -eq 0 ] && [ "$got_hash" = "$pkg_hash" ]; then
              if [ ! -d "$pkg_dir" ]; then
                mv "$src_dir" "$pkg_dir"
              fi
              rm -rf "${tmp_stage:?}"
              fetched=1
              break
            fi
            if [ "$rc" -eq 0 ]; then
              echo "error: unpacked $pkg_name hashes to '$got_hash', expected '$pkg_hash'" >>"$fetch_log"
              rc=1
            fi
          else
            rc=$?
          fi
          rm -rf "${tmp_stage:?}"
          echo "    fetch $pkg_name attempt $attempt/$cmake_fetch_attempts failed (rc=$rc)" >&2
          tail -n 10 "$fetch_log" >&2 || true
          if [ "$attempt" -lt "$cmake_fetch_attempts" ]; then
            sleep $((attempt * 5))
          fi
        elif run_with_timeout "$cmake_fetch_timeout_s" env "ZIG_GLOBAL_CACHE_DIR=$cmake_zig_cache" "$zig_bin" fetch "$pkg_url" >"$fetch_log" 2>&1; then
          fetched=1
          break
        else
          rc=$?
          echo "    fetch $pkg_name attempt $attempt/$cmake_fetch_attempts failed (rc=$rc)" >&2
          tail -n 10 "$fetch_log" >&2 || true
          if [ "$attempt" -lt "$cmake_fetch_attempts" ]; then
            sleep $((attempt * 5))
          fi
        fi
      done
      if [ "$fetched" -ne 1 ]; then
        echo "error: failed to pre-warm CMake zig package $pkg_name ($pkg_url) after $cmake_fetch_attempts attempts (log: $fetch_log)" >&2
        tail -n 40 "$fetch_log" >&2 || true
        exit 1
      fi
    fi
  done < <(python3 - "$REPO_ROOT/build.zig.zon" <<'PY_ZON'
import re, sys
from pathlib import Path

text = Path(sys.argv[1]).read_text(encoding="utf-8")
for m in re.finditer(r"\.([A-Za-z0-9_]+)\s*=\s*\.\{([^}]*)\}", text, re.S):
    name, body = m.group(1), m.group(2)
    u = re.search(r'\.url\s*=\s*"([^"]+)"', body)
    h = re.search(r'\.hash\s*=\s*"([^"]+)"', body)
    if u and h and u.group(1).startswith("https://"):
        print(f"{name}\t{u.group(1)}\t{h.group(1)}")
PY_ZON
)
fi

# Warm the one shared prerequisite BEFORE the pool starts.
echo "==> Warming shared build/compile_commands.json (serial, pre-pool)"
if ! cmake -DCMAKE_TOOLCHAIN_FILE="$REPO_ROOT/cmake/toolchain-ra8d2.cmake" -B "$REPO_ROOT/build" "$REPO_ROOT" >"$LOG_DIR/compile_commands.log" 2>&1; then
  echo "error: failed to generate build/compile_commands.json (log: $LOG_DIR/compile_commands.log)" >&2
  tail -n 40 "$LOG_DIR/compile_commands.log" >&2 || true
  echo "error: zig=$(command -v zig || echo missing) version=$(zig version 2>/dev/null || echo unknown) cmake=$(cmake --version | head -n1) generator=${CMAKE_GENERATOR:-default}" >&2
  df -h "$REPO_ROOT/build" "$LOG_DIR" 2>/dev/null || true
  exit 1
fi

# Prebuild the universal first-party library archive ONCE, then hand every
# eligible per-app build a pointer to it so it links the archive instead of
# recompiling ~180 identical library sources (ra8_core / ra8_hal / ra8_net_pal
# / ra8_usb_pal / board / ra8_secure_app) into its own ELF. That redundant
# recompile -- ~180 sources x ~200 apps -- was the dominant cost of this gate.
# cmake/ra8_add_app.cmake reads RA8_SHARED_LIB_ARCHIVE at configure time and
# links it with --whole-archive (+ the toolchain --gc-sections), producing a
# byte-identical flashable image to the from-source build. Ineligible apps
# (TrustZone -mcmse, non-ek board, insecure-crypto opt-in) ignore the archive
# and compile from source, so their objects and gates (e.g. the tz_nsc_cgc_usb
# SG-veneer offsets) stay correct. Set RA8_NO_SHARED_LIBS=1 to force every app
# back onto the from-source path (the pre-fast-path behaviour).
SHARED_LIB_DIR="$REPO_ROOT/build/shared_libs"
SHARED_LIB_ARCHIVE="$SHARED_LIB_DIR/libra8_shared_ek_ra8d2.a"
if [ "${RA8_NO_SHARED_LIBS:-0}" != "1" ]; then
  echo "==> Prebuilding the universal library archive (serial, pre-pool)"
  if cmake -S "$REPO_ROOT/cmake/shared_libs" -B "$SHARED_LIB_DIR" \
    -DCMAKE_TOOLCHAIN_FILE="$REPO_ROOT/cmake/toolchain-ra8d2.cmake" \
    -DCMAKE_BUILD_TYPE=RelWithDebInfo \
    >"$LOG_DIR/shared_libs.log" 2>&1 &&
    cmake --build "$SHARED_LIB_DIR" --parallel "$MAX_JOBS" \
      >>"$LOG_DIR/shared_libs.log" 2>&1 &&
    [ -f "$SHARED_LIB_ARCHIVE" ]; then
    export RA8_SHARED_LIB_ARCHIVE="$SHARED_LIB_ARCHIVE"
    echo "    archive ready: $SHARED_LIB_ARCHIVE"
  else
    echo "error: failed to prebuild $SHARED_LIB_ARCHIVE (log: $LOG_DIR/shared_libs.log)" >&2
    echo "       the shared libraries do not compile under the canonical flags;" >&2
    echo "       fix that, or set RA8_NO_SHARED_LIBS=1 to force the from-source path." >&2
    exit 1
  fi
else
  echo "==> RA8_NO_SHARED_LIBS=1: every app compiles the libraries from source"
fi

# Bounded worker pool across apps. Records are NUL-delimited so selected IDs are
# each one argv even if a future valid identifier contains whitespace. The
# shared dispatcher falls back to a strict serial loop if xargs -P is absent.
records=()
for i in "${!apps[@]}"; do
  records+=("$i"$'\034'"${apps[$i]}")
done
printf '%s\0' "${records[@]}" |
  ra8_app_batch_dispatch_nul "$MAX_JOBS" bash -c 'build_one_app "$@"' _

# Reconstruct results in the original alphabetical app order from status files.
results=()
fail_count=0
for i in "${!apps[@]}"; do
  app="${apps[$i]}"
  printf -v status_slot '%04d' "$i"
  status_file="$STATUS_DIR/$status_slot"
  if [ -f "$status_file" ] && [ "$(cat "$status_file")" = "0" ]; then
    results+=("PASS")
  else
    results+=("FAIL")
    fail_count=$((fail_count + 1))
  fi
done

echo
echo "============================================================"
echo " Build summary"
echo "============================================================"
printf " %-56s  %-8s\n" "Configuration" "Status"
printf " %-56s  %-8s\n" "--------------------------------------------------------" "--------"
for i in "${!apps[@]}"; do
  printf " %-56s  %-8s\n" "${apps[$i]}" "${results[$i]}"
done
echo "============================================================"
total="${#apps[@]}"
pass_count=$((total - fail_count))
echo " Total: $total   Passed: $pass_count   Failed: $fail_count"
echo "============================================================"

if [ "$fail_count" -gt 0 ]; then
  echo >&2
  echo "==> Failure log tails ($fail_count failed)" >&2
  for i in "${!apps[@]}"; do
    printf -v status_slot '%04d' "$i"
    if [ "${results[$i]}" != "PASS" ]; then
      app_name="$(python3 "$REPO_ROOT/scripts/dev/ra8_apps.py" name "${apps[$i]}" 2>/dev/null || echo unknown)"
      log_file="$LOG_DIR/${status_slot}-${app_name}.log"
      echo "--- ${apps[$i]} ($log_file) ---" >&2
      tail -n 40 "$log_file" >&2 || true
    fi
  done
  exit 1
fi

exit 0
