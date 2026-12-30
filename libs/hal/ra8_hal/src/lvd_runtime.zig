//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the LVD runtime controls (RA8FW-739). The channel map and helpers are in lvd.zig.

const common = @import("hal_common.zig");
const prcr = @import("internal/prcr.zig");
const rt = @import("internal/lvd_runtime.zig");
const lvd_events = @import("internal/lvd_events.zig");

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
fn lvd_internal_cr0_rmw(map: *const lvd_events.Map, clear_mask: u8, set_bits: u8) void {
    lvd_internal.cr0Rmw(LvdHw{}, map.*, clear_mask, set_bits);
}
fn lvd_internal_validate_div(div: u8) u16 {
    return if (lvd_internal.divOk(div)) lvd_internal.codes.ok else lvd_internal.codes.invalid_arg;
}
fn lvd_internal_read_ri(map: *const lvd_events.Map) u8 {
    return LvdHw.read8(.{}, map.cr0) & lvd_internal.cr0.ri;
}

const Lvd = struct {
    pub const read8 = common.AbsMmio.read8;
    pub const write8 = common.AbsMmio.write8;
    pub fn channelToIdx(_: Lvd, channel: u8, idx: *u8) u16 {
        return lvd_internal_channel_to_idx(channel, idx);
    }
    pub fn map(_: Lvd, idx: u8) lvd_events.Map {
        return ra8_lvd_map[idx];
    }
    pub fn cr0Rmw(_: Lvd, m: *const lvd_events.Map, clear_mask: u8, set_bits: u8) void {
        lvd_internal_cr0_rmw(m, clear_mask, set_bits);
    }
    pub fn validateDiv(_: Lvd, div: u8) u16 {
        return lvd_internal_validate_div(div);
    }
    pub fn readRi(_: Lvd, m: *const lvd_events.Map) u8 {
        return lvd_internal_read_ri(m);
    }
    pub const errVal = common.Log(tag).errVal;
    pub const err = common.Log(tag).err;
};

pub fn ra8_lvd_enable_irq(channel: u8) u16 {
    const window = prcr.open(@ptrFromInt(prcr.addr), prcr.unlock_pvd);
    defer window.close();
    return rt.enableIrq(Lvd{}, channel);
}

pub fn ra8_lvd_disable_irq(channel: u8) u16 {
    const window = prcr.open(@ptrFromInt(prcr.addr), prcr.unlock_pvd);
    defer window.close();
    return rt.disableIrq(Lvd{}, channel);
}

pub fn ra8_lvd_enable_reset(channel: u8) u16 {
    const window = prcr.open(@ptrFromInt(prcr.addr), prcr.unlock_pvd);
    defer window.close();
    return rt.enableReset(Lvd{}, channel);
}

pub fn ra8_lvd_disable_reset(channel: u8) u16 {
    const window = prcr.open(@ptrFromInt(prcr.addr), prcr.unlock_pvd);
    defer window.close();
    return rt.disableReset(Lvd{}, channel);
}

pub fn ra8_lvd_enable_cmpe(channel: u8) u16 {
    const window = prcr.open(@ptrFromInt(prcr.addr), prcr.unlock_pvd);
    defer window.close();
    return rt.enableCmpe(Lvd{}, channel);
}

pub fn ra8_lvd_disable_cmpe(channel: u8) u16 {
    const window = prcr.open(@ptrFromInt(prcr.addr), prcr.unlock_pvd);
    defer window.close();
    return rt.disableCmpe(Lvd{}, channel);
}

pub fn ra8_lvd_set_filter(channel: u8, filter_div: u8, filter_en: bool) u16 {
    const window = prcr.open(@ptrFromInt(prcr.addr), prcr.unlock_pvd);
    defer window.close();
    return rt.setFilter(Lvd{}, channel, filter_div, filter_en);
}

pub fn ra8_lvd_set_hysteresis_mode(channel: u8, hyst: u8) u16 {
    const window = prcr.open(@ptrFromInt(prcr.addr), prcr.unlock_pvd);
    defer window.close();
    return rt.setHysteresisMode(Lvd{}, channel, hyst);
}

pub fn ra8_lvd_set_negate_mode(channel: u8, negate: u8) u16 {
    const window = prcr.open(@ptrFromInt(prcr.addr), prcr.unlock_pvd);
    defer window.close();
    return rt.setNegateMode(Lvd{}, channel, negate);
}

pub fn ra8_lvd_get_status(channel: u8, out: ?*rt.Status) u16 {
    return rt.getStatus(Lvd{}, channel, out);
}

pub fn ra8_lvd_clear_status(channel: u8) u16 {
    const window = prcr.open(@ptrFromInt(prcr.addr), prcr.unlock_pvd);
    defer window.close();
    return rt.clearStatus(Lvd{}, channel);
}
