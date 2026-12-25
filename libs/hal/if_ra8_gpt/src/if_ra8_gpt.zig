//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `if_ra8_gpt` (zero `export fn` emissions).

pub const abi = struct {
    pub extern fn fw_timer_ra8_iface() callconv(.c) *const anyopaque;
    pub extern fn fw_pwm_ra8_iface() callconv(.c) *const anyopaque;
};
