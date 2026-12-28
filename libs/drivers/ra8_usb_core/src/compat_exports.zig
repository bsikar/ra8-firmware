//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Temporary C-ABI weak-hook export for `ra8_usb_core`.
//! `libs/os/fw_rtos/src/hooks.zig` and `libs/core/fw_core/src/internal/time/hooks.zig`
//! resolve `ux_dcd_ra8_usb_irq_reenable` via weak `@extern`. Delete once those
//! hooks migrate to pure-Zig DI registration.

const dcd = @import("ux_dcd_ra8_usb.zig");

pub export fn ux_dcd_ra8_usb_irq_reenable() callconv(.c) void {
    dcd.ux_dcd_ra8_usb_irq_reenable();
}
