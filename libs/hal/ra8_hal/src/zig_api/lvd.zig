//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for `ra8_hal` voltage-monitor internal helpers.

const lvd_mod = @import("../internal/lvd.zig");
const lvd_events = @import("../internal/lvd_events.zig");

pub const ChannelMap = lvd_events.Map;

pub const g_lvd_map = @import("../lvd.zig").ra8_lvd_map;

const LvdHw = struct {
    pub fn read8(_: @This(), a: usize) u8 {
        return @as(*volatile u8, @ptrFromInt(a)).*;
    }
    pub fn write8(_: @This(), a: usize, v: u8) void {
        @as(*volatile u8, @ptrFromInt(a)).* = v;
    }
};
pub const rejectHvdAfter = lvd_mod.rejectHvdAfter;
pub const setRiBit = lvd_mod.setRiBit;
pub fn channelToIdx(channel: u8, out_idx: *u8) u16 {
    out_idx.* = lvd_mod.channelIdx(channel) orelse return lvd_mod.codes.invalid_arg;
    return lvd_mod.codes.ok;
}
pub fn validateDiv(div: u8) u16 {
    return if (lvd_mod.divOk(div)) lvd_mod.codes.ok else lvd_mod.codes.invalid_arg;
}
pub fn readRi(map: *const ChannelMap) u8 {
    return LvdHw.read8(.{}, map.cr0) & lvd_mod.cr0.ri;
}
pub fn cr0Rmw(map: *const ChannelMap, clear_mask: u8, set_bits: u8) void {
    lvd_mod.cr0Rmw(LvdHw{}, map.*, clear_mask, set_bits);
}

pub const channelDeinit = @import("../lvd.zig").ra8_lvd_channel_deinit;
pub const channelInit = @import("../lvd.zig").ra8_lvd_channel_init;
pub const setIrqEdge = @import("../lvd.zig").ra8_lvd_set_irq_edge;
pub const setIrqKind = @import("../lvd.zig").ra8_lvd_set_irq_kind;
pub const setThreshold = @import("../lvd.zig").ra8_lvd_set_threshold;

pub const attachChannelHandler = @import("../lvd_events.zig").ra8_lvd_attach_channel_handler;
pub const attachHandler = @import("../lvd_events.zig").ra8_lvd_attach_handler;
pub const cancelDeepStandbyPath = @import("../lvd_events.zig").ra8_lvd_cancel_deep_standby_path;
pub const configureForStandby = @import("../lvd_events.zig").ra8_lvd_configure_for_standby;
pub const disableElcEvent = @import("../lvd_events.zig").ra8_lvd_disable_elc_event;
pub const dispatch = @import("../lvd_events.zig").ra8_lvd_dispatch;
pub const enableElcEvent = @import("../lvd_events.zig").ra8_lvd_enable_elc_event;
pub const filterDelayUs = @import("../lvd_events.zig").ra8_lvd_filter_delay_us;
pub const relockNChannels = @import("../lvd_events.zig").ra8_lvd_relock_n_channels;
pub const setSecurity = @import("../lvd_events.zig").ra8_lvd_set_security;
pub const unlockNChannels = @import("../lvd_events.zig").ra8_lvd_unlock_n_channels;

pub const clearStatus = @import("../lvd_runtime.zig").ra8_lvd_clear_status;
pub const disableCmpe = @import("../lvd_runtime.zig").ra8_lvd_disable_cmpe;
pub const disableIrq = @import("../lvd_runtime.zig").ra8_lvd_disable_irq;
pub const disableReset = @import("../lvd_runtime.zig").ra8_lvd_disable_reset;
pub const enableCmpe = @import("../lvd_runtime.zig").ra8_lvd_enable_cmpe;
pub const enableIrq = @import("../lvd_runtime.zig").ra8_lvd_enable_irq;
pub const enableReset = @import("../lvd_runtime.zig").ra8_lvd_enable_reset;
pub const getStatus = @import("../lvd_runtime.zig").ra8_lvd_get_status;
pub const setFilter = @import("../lvd_runtime.zig").ra8_lvd_set_filter;
pub const setHysteresisMode = @import("../lvd_runtime.zig").ra8_lvd_set_hysteresis_mode;
pub const setNegateMode = @import("../lvd_runtime.zig").ra8_lvd_set_negate_mode;

pub const Cfg = @import("../internal/lvd.zig").Cfg;
pub const Status = @import("../internal/lvd_runtime.zig").Status;
