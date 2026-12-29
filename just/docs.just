# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#

set working-directory := ".."

# Show documentation help menu
default:
    @echo "DOCS - Documentation, Dashboards & Architecture Audits"
    @echo ""
    @echo "COMMANDS:"
    @echo "  just docs::clean          Remove generated documentation"
    @echo "  just docs::sizes          Summarize app .text/.data/.bss footprints"
    @echo "  just docs::audit_init     Audit peripheral init order across apps"
    @echo ""

# Remove generated documentation
clean:
    rm -rf build/docs

# Summarize built app footprints into ignored build/reports/APP_SIZES.md
sizes:
    #!/usr/bin/env bash
    set -euo pipefail
    mkdir -p build/reports
    "${RA8_ZIG:-zig}" build app-sizes | tee build/reports/APP_SIZES.md

# Run the read-only init-order audit across apps
audit_init:
    /bin/bash -p scripts/dev/ra8_dev.sh audit-init
