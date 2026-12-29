#!/bin/bash -p
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# SHEBANG-SECURITY: -p blocks BASH_ENV and exported-function startup injection.
#
# scripts/ci/run_main_eil_ek_ra8d2.sh -- build the ek-ra8d2 EIL+HIL union in
# parallel, run pure-Zig `zig build eil` reusing those ELFs, and publish the
# ek-ra8d2 HIL ELF artifact set.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd -P)"
cd "$REPO_ROOT"

/bin/bash -p scripts/ci/ra8_ci_tools.sh partition --summary

/bin/bash -p scripts/ci/ra8_ci_tools.sh partition --set ek-ra8d2-matrix --nul |
  RA8_PREWARM=1 /bin/bash -p scripts/builders/all_examples.sh --selected0

while IFS= read -r -d '' extra_app; do
  [ -n "$extra_app" ] || continue
  /bin/bash -p scripts/dev/run_just.sh apps::build "$extra_app"
done < <(/bin/bash -p scripts/ci/ra8_ci_tools.sh partition --set ek-ra8d2-extra --nul)

zig build eil -Dboard=ek-ra8d2 -Dskip-build=true

if [ "${RA8_SKIP_PUBLISH:-0}" != "1" ]; then
  run_id="${GITHUB_RUN_ID:?GITHUB_RUN_ID must be set when publishing HIL artifacts}"
  commit_sha="${GITHUB_SHA:?GITHUB_SHA must be set when publishing HIL artifacts}"
  /bin/bash -p scripts/hil/artifact_store.sh publish \
    --board ek-ra8d2 \
    --run-id "$run_id" \
    --sha "$commit_sha"
fi
