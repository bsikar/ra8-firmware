# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#

set working-directory := ".."

# Show app filter help menu
default:
    @echo "APP FILTERS - Firmware Examples by Target Board"
    @echo ""
    @echo "TARGET BOARD FILTERS:"
    @echo "  just apps::filter::ek_ra8d2    EK-RA8D2 Cortex-M85 + M33 examples"
    @echo "  just apps::filter::fpb_ra8e1   FPB-RA8E1 Cortex-M85 examples"
    @echo "  just apps::filter::fpb_ra4t1   FPB-RA4T1 Cortex-M33 examples"
    @echo "  just apps::filter::ra8p1       RA8P1 Cortex-M85 + NPU foundation apps"
    @echo ""

# Filter EK-RA8D2 firmware examples
ek_ra8d2:
    /bin/bash -p scripts/dev/ra8_dev.sh apps list ek_ra8d2

# Filter FPB-RA8E1 firmware examples
fpb_ra8e1:
    /bin/bash -p scripts/dev/ra8_dev.sh apps list fpb_ra8e1

# Filter FPB-RA4T1 firmware examples
fpb_ra4t1:
    /bin/bash -p scripts/dev/ra8_dev.sh apps list fpb_ra4t1

# Filter RA8P1 Cortex-M85 + NPU foundation applications
ra8p1:
    /bin/bash -p scripts/dev/ra8_dev.sh apps list ra8p1_foundation
