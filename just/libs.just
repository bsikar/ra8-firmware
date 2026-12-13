# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#

set working-directory := ".."

# Show library help menu
default:
    @echo "LIB - Firmware Shared Libraries"
    @echo ""
    @echo "COMMANDS:"
    @echo "  just libs::list              List all discovered shared libraries"
    @echo "  just libs::search <keyword>  Search shared libraries by keyword"
    @echo "  just libs::new <name>        Scaffold a new shared library"
    @echo ""

# Scaffold a new shared library
new name="":
    #!/usr/bin/env bash
    set -euo pipefail
    if [ -z "{{ name }}" ]; then
        echo "Error: Please specify a name for the new library."
        echo "Usage: just libs::new <name>"
        exit 1
    fi
    /bin/bash -p scripts/dev/ra8_dev.sh scaffold lib "{{ name }}"

# List all shared libraries
list:
    /bin/bash -p scripts/dev/ra8_dev.sh libs

# Search shared libraries by keyword
search keyword="":
    #!/usr/bin/env bash
    set -euo pipefail
    if [ -z "{{ keyword }}" ]; then
        echo "Error: Please specify a keyword to search."
        echo "Usage: just libs::search <keyword>"
        exit 1
    fi
    /bin/bash -p scripts/dev/ra8_dev.sh libs "{{ keyword }}"
