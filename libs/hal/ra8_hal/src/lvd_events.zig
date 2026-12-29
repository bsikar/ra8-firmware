//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the LVD event functions (RA8FW-625). The channel map and CR0 helpers are in lvd.zig.

const common = @import("hal_common.zig");
const ev = @import("internal/lvd_events.zig");

const tag = "LVD";

const ra8_lvd_map = @import("lvd.zig").ra8_lvd_map;
const lvd_internal = @import("internal/lvd.zig");
const LvdHw = struct {
    pub fn read8(_: @This(), a: usize) u8 {
        return @as(*volatile u8, @ptrFromInt(a)).*;
    }
    pub fn write8(_: @This(), a: usize, v: u8) void {
        @as(*volatile u8, @ptrFromInt(a)).* = v;
    }
};
fn lvd_internal_channel_to_idx(channel: u8, out_idx: *u8) u16 {
    out_idx.* = lvd_internal.channelIdx(channel) orelse return lvd_internal.codes.invalid_arg;
    return lvd_internal.codes.ok;
}
fn lvd_internal_cr0_rmw(map: *const ev.Map, clear_mask: u8, set_bits: u8) void {
    lvd_internal.cr0Rmw(LvdHw{}, map.*, clear_mask, set_bits);
}

const Lvd = struct {
    pub const read8 = common.AbsMmio.read8;
    pub const write8 = common.AbsMmio.write8;
    pub const write32 = common.AbsMmio.write32;
    pub fn channelToIdx(_: Lvd, channel: u8, idx: *u8) u16 {
        return lvd_internal_channel_to_idx(channel, idx);
    }
    pub fn map(_: Lvd, idx: u8) ev.Map {
        return ra8_lvd_map[idx];
    }
    pub fn cr0Rmw(_: Lvd, m: *const ev.Map, clear_mask: u8, set_bits: u8) void {
        lvd_internal_cr0_rmw(m, clear_mask, set_bits);
    }
    pub const errVal = common.Log(tag).errVal;
};

pub const state_slot = common.SharedVar(ev.State, "__ra8_hal_lvd_events_state", .{});

pub fn ra8_lvd_set_security(mask: u32) u16 {
    return ev.setSecurity(Lvd{}, mask);
}

pub fn ra8_lvd_unlock_n_channels() u16 {
    return ev.unlockN(Lvd{});
}

pub fn ra8_lvd_relock_n_channels() u16 {
    return ev.relockN(Lvd{});
}

pub fn ra8_lvd_enable_elc_event(channel: u8) u16 {
    return ev.enableElcEvent(Lvd{}, channel);
}

pub fn ra8_lvd_disable_elc_event(channel: u8) u16 {
    return ev.disableElcEvent(Lvd{}, channel);
}

pub fn ra8_lvd_configure_for_standby(channel: u8) u16 {
    return ev.configureForStandby(Lvd{}, channel);
}

pub fn ra8_lvd_cancel_deep_standby_path() u16 {
    return ev.cancelDeepStandbyPath(Lvd{});
}

pub fn ra8_lvd_filter_delay_us(div: u8, loco_hz: u32) u32 {
    return ev.filterDelayUs(div, loco_hz);
}

pub fn ra8_lvd_attach_handler(f: ev.EventFn, ctx: ?*anyopaque) u16 {
    const irq = common.irqSave();
    defer common.irqRestore(irq);
    return ev.attachHandler(&state_slot.ptr().*, f, ctx);
}

pub fn ra8_lvd_attach_channel_handler(channel: u8, f: ev.EventFn, ctx: ?*anyopaque) u16 {
    const irq = common.irqSave();
    defer common.irqRestore(irq);
    return ev.attachChannelHandler(&state_slot.ptr().*, Lvd{}, channel, f, ctx);
}

pub fn ra8_lvd_dispatch(channel: u8) void {
    ev.dispatch(&state_slot.ptr().*, Lvd{}, channel);
}
