//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for `ra8_hal` voltage-monitor internal helpers.

const lvd_mod = @import("../internal/lvd.zig");
const lvd_events = @import("../internal/lvd_events.zig");

pub const ChannelMap = lvd_events.Map;

pub extern var g_lvd_map: [4]ChannelMap;

pub extern fn priv_ra8_lvd_internal_reject_hvd_after(hvd_val: u32, after_assert_val: u32, hysteresis: u32, negate: u32) callconv(.c) bool;
pub extern fn priv_ra8_lvd_internal_set_ri_bit(reset_val: u32, reset_on_rise_val: u32, response: u32) callconv(.c) bool;
pub extern fn priv_ra8_lvd_internal_channel_to_idx(channel: u8, out_idx: *u8) callconv(.c) u16;
pub extern fn priv_ra8_lvd_internal_validate_div(div: u8) callconv(.c) u16;
pub extern fn priv_ra8_lvd_internal_read_ri(map: *const ChannelMap) callconv(.c) u8;
pub extern fn priv_ra8_lvd_internal_cr0_rmw(map: *const ChannelMap, clear_mask: u8, set_bits: u8) callconv(.c) void;
