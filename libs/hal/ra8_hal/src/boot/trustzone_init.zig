//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared RA8 default TrustZone bring-up: programs ARMv8-M SAU regions,
//! Renesas PSCU/CPSCU/SYSC/PMISC/ELC Security Attribution Registers (SAR),
//! and `NVIC_ITNS0..3` deterministically before Non-secure handoff.
//! [Ring 1 / Boot] {World: S}

const boot_options = @import("boot_options");
const ra8_hal = @import("ra8_hal");

pub fn trustzoneInitWithConfig(sar_cfg: *const ra8_hal.tz_sar.Config) u16 {
    if (!boot_options.trust_zone) return 0;
    const sau_rc = ra8_hal.abi.ra8_sau_apply_boot_map();
    if (sau_rc != 0) return sau_rc;
    return ra8_hal.tz_sar.apply(sar_cfg);
}

pub fn trustzoneInit() void {
    if (!boot_options.trust_zone) return;
    _ = ra8_hal.abi.ra8_sau_apply_boot_map();
    _ = ra8_hal.tz_sar.applyBootConfig();
}
