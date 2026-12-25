//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for `ra8_hal` Clock Frequency Accuracy Measurement Circuit.

const cac_mod = @import("../internal/cac.zig");

pub const status_none: u8 = 0x00;
pub const status_ferrf: u8 = cac_mod.status_ferrf;
pub const status_mendf: u8 = cac_mod.status_mendf;
pub const status_ovff: u8 = cac_mod.status_ovff;

pub const EventFn = *const fn (ctx: ?*anyopaque, status_mask: u8) callconv(.c) void;

pub extern fn ra8_cac_init(upper: u16, lower: u16) callconv(.c) u16;
pub extern fn ra8_cac_measure(out_count: ?*u16) callconv(.c) u16;
pub extern fn ra8_cac_deinit() callconv(.c) u16;
pub extern fn ra8_cac_get_status(out_mask: ?*u8) callconv(.c) u16;
pub extern fn ra8_cac_clear_status(mask: u8) callconv(.c) u16;
pub extern fn ra8_cac_attach_handler(func: ?EventFn, ctx: ?*anyopaque) callconv(.c) u16;
pub extern fn ra8_cac_dispatch() callconv(.c) void;
pub extern fn ra8_cac_enter_stop() callconv(.c) u16;
pub extern fn ra8_cac_exit_stop() callconv(.c) u16;
