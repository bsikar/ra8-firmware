//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared RA8 default TrustZone bring-up. [Ring 1 / Boot] {World: S}

const boot_options = @import("boot_options");
const ra8_hal = @import("ra8_hal");

pub fn trustzoneInit() void {
    if (!boot_options.trust_zone) return;
    _ = ra8_hal.abi.ra8_sau_apply_boot_map();
}
