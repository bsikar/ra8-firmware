//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for `ra8_hal` 12-bit DAC (DAC_B).

const impl = @import("../internal/dac_b.zig");
const d_dac = @import("../direct/dac_b.zig");

pub const Cfg = impl.Cfg;
pub const UpdateFn = *const fn (ctx: ?*anyopaque, channel: u8) void;

pub const channel_count = impl.channel_count;
pub const max_value = impl.max_value;
pub const clamp = impl.clamp;

pub const init = d_dac.ra8_dac_b_init;
pub const write = d_dac.ra8_dac_b_write;
pub const initConfigured = d_dac.ra8_dac_b_init_configured;
pub const deinit = d_dac.ra8_dac_b_deinit;
pub const setVref = d_dac.ra8_dac_b_set_vref;
pub const setOutputEnable = d_dac.ra8_dac_b_set_output_enable;
pub const getStatus = d_dac.ra8_dac_b_get_status;
pub const clearStatus = d_dac.ra8_dac_b_clear_status;
pub const attachHandler = d_dac.ra8_dac_b_attach_handler;
pub const enterStop = d_dac.ra8_dac_b_enter_stop;
pub const exitStop = d_dac.ra8_dac_b_exit_stop;
pub const dispatchUpdate = d_dac.ra8_dac_b_dispatch_update;
