//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for `ra8_hal` voltage-monitor internal helpers.

const lvd_mod = @import("../internal/lvd.zig");
const lvd_events = @import("../internal/lvd_events.zig");

pub const ChannelMap = lvd_events.Map;

pub extern var g_lvd_map: [4]ChannelMap;

const LvdHw = struct {
    pub fn read8(_: @This(), a: usize) u8 {
        return @as(*volatile u8, @ptrFromInt(a)).*;
    }
    pub fn write8(_: @This(), a: usize, v: u8) void {
        @as(*volatile u8, @ptrFromInt(a)).* = v;
    }
};
pub fn priv_ra8_lvd_internal_reject_hvd_after(hvd_val: u32, after_assert_val: u32, hysteresis: u32, negate: u32) callconv(.c) bool {
    return lvd_mod.rejectHvdAfter(hvd_val, after_assert_val, hysteresis, negate);
}
pub fn priv_ra8_lvd_internal_set_ri_bit(reset_val: u32, reset_on_rise_val: u32, response: u32) callconv(.c) bool {
    return lvd_mod.setRiBit(reset_val, reset_on_rise_val, response);
}
pub fn priv_ra8_lvd_internal_channel_to_idx(channel: u8, out_idx: *u8) callconv(.c) u16 {
    out_idx.* = lvd_mod.channelIdx(channel) orelse return lvd_mod.codes.invalid_arg;
    return lvd_mod.codes.ok;
}
pub fn priv_ra8_lvd_internal_validate_div(div: u8) callconv(.c) u16 {
    return if (lvd_mod.divOk(div)) lvd_mod.codes.ok else lvd_mod.codes.invalid_arg;
}
pub fn priv_ra8_lvd_internal_read_ri(map: *const ChannelMap) callconv(.c) u8 {
    return LvdHw.read8(.{}, map.cr0) & lvd_mod.cr0.ri;
}
pub fn priv_ra8_lvd_internal_cr0_rmw(map: *const ChannelMap, clear_mask: u8, set_bits: u8) callconv(.c) void {
    lvd_mod.cr0Rmw(LvdHw{}, map.*, clear_mask, set_bits);
}
