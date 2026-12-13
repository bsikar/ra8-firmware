#!/bin/bash -p
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# SHEBANG-SECURITY: -p blocks BASH_ENV and exported-function startup injection.
#
# scripts/ci/run_main_build_cross.sh -- build the disjoint non-EIL/HIL
# configuration remainder on main so targets built in EIL jobs are never built
# twice.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd -P)"
cd "$REPO_ROOT"

/bin/bash -p scripts/ci/ra8_ci_tools.sh partition --summary

/bin/bash -p scripts/ci/ra8_ci_tools.sh partition --set build-cross-remainder --nul |
  RA8_PREWARM=1 /bin/bash -p scripts/builders/all_examples.sh --selected0
