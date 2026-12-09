#!/bin/bash -p
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# SHEBANG-SECURITY: -p blocks BASH_ENV and exported-function startup injection.
#
# scripts/ci/run_main_eil_ek_ra8d2.sh -- build the ek-ra8d2 EIL+HIL union in
# parallel, run smoke.sh reusing those ELFs, restore RelWithDebInfo on any
# dualcore ITM Debug rebuilds, and publish the ek-ra8d2 HIL ELF artifact set.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd -P)"
cd "$REPO_ROOT"

python3 scripts/ci/main_build_partition.py --summary

python3 scripts/ci/main_build_partition.py --set ek-ra8d2-matrix --nul |
  RA8_PREWARM=1 /bin/bash -p scripts/builders/all_examples.sh --selected0

while IFS= read -r -d '' extra_app; do
  [ -n "$extra_app" ] || continue
  /bin/bash -p scripts/dev/run_just.sh apps::build "$extra_app"
done < <(python3 scripts/ci/main_build_partition.py --set ek-ra8d2-extra --nul)

/bin/bash -p scripts/emu/smoke.sh --skip-build

# smoke.sh rebuilds dualcore_itm_apps in Debug for ITM assertions; restore their
# canonical RelWithDebInfo ELFs before publishing to the HIL artifact store.
dualcore_apps_raw="$(
  /bin/bash -p -c 'set -e; ROOT="$1"; . "$ROOT/scripts/emu/smoke_apps.sh"; printf "%s\n" "${dualcore_itm_apps:-}"' \
    _ "$REPO_ROOT"
)"
shared_lib_archive="$REPO_ROOT/build/shared_libs/libra8_shared_ek_ra8d2.a"
for dc_app in $dualcore_apps_raw; do
  dc_id="$(python3 scripts/dev/ra8_apps.py id "$dc_app")"
  dc_dir="$(python3 scripts/dev/ra8_apps.py dir "$dc_id")"
  rm -rf "$dc_dir/build"
  if [ -f "$shared_lib_archive" ]; then
    RA8_SHARED_LIB_ARCHIVE="$shared_lib_archive" \
      /bin/bash -p scripts/dev/run_just.sh apps::build "$dc_id" RelWithDebInfo
  else
    /bin/bash -p scripts/dev/run_just.sh apps::build "$dc_id" RelWithDebInfo
  fi
done

if [ "${RA8_SKIP_PUBLISH:-0}" != "1" ]; then
  run_id="${GITHUB_RUN_ID:?GITHUB_RUN_ID must be set when publishing HIL artifacts}"
  commit_sha="${GITHUB_SHA:?GITHUB_SHA must be set when publishing HIL artifacts}"
  /bin/bash -p scripts/hil/artifact_store.sh publish \
    --board ek-ra8d2 \
    --run-id "$run_id" \
    --sha "$commit_sha"
fi
