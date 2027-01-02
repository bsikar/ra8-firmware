//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for `ra8_hal` Clock Frequency Accuracy Measurement Circuit.

const cac_mod = @import("../internal/cac.zig");

pub const status_none: u8 = 0x00;
pub const status_ferrf: u8 = cac_mod.status_ferrf;
pub const status_mendf: u8 = cac_mod.status_mendf;
pub const status_ovff: u8 = cac_mod.status_ovff;

pub const EventFn = *const fn (ctx: ?*anyopaque, status_mask: u8) void;

pub const ra8_cac_init = @import("../cac.zig").ra8_cac_init;
pub const ra8_cac_measure = @import("../cac.zig").ra8_cac_measure;
pub const ra8_cac_deinit = @import("../cac.zig").ra8_cac_deinit;
pub const ra8_cac_get_status = @import("../cac.zig").ra8_cac_get_status;
pub const ra8_cac_clear_status = @import("../cac.zig").ra8_cac_clear_status;
pub const ra8_cac_attach_handler = @import("../cac.zig").ra8_cac_attach_handler;
pub inline fn ra8_cac_dispatch() void {
    const target = @import("../cac.zig").ra8_cac_dispatch;
    target();
}
pub const ra8_cac_enter_stop = @import("../cac.zig").ra8_cac_enter_stop;
pub const ra8_cac_exit_stop = @import("../cac.zig").ra8_cac_exit_stop;
