//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL export for the graphics power domain bring-up via hw_lpm_graphics.zig.

const hw = @import("../hw_lpm_graphics.zig");

/// `ra8_err_t ra8_lpm_graphics_power_on(uint32_t timeout_iters)`.
pub fn ra8_lpm_graphics_power_on(timeout_iters: u32) u16 {
    return hw.powerOn(timeout_iters);
}
