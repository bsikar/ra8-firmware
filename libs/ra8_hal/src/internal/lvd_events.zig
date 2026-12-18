//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Voltage-monitor event layer (RA8FW-625), ported from ra8_lvd_events.c.
//! Registers and the lvd_abi.zig channel-map helpers are reached through an
//! `lvd` ops value so host tests can stand in for the hardware.

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const not_supported: u16 = 0x107;

/// Absolute PVD register addresses (HUM 8.2.1 p 302, 8.2.10 p 309).
const pvdlr_off: usize = 0x4001EB34;
const pvdsar_off: usize = 0x400083CC;

pub const pvdsar_mask_all: u32 = 0x3;
pub const pvdlr_unlock: u8 = 0x00;
pub const pvdlr_relock: u8 = 0x01;
pub const sr_det: u8 = 0x01;
pub const cr0_dfdis: u8 = 0x02;
pub const cr0_cmpe: u8 = 0x04;
pub const cr0_ri: u8 = 0x40;
pub const cr0_rn: u8 = 0x80;

pub const map_count = 4;
pub const nmi_channel_count = 2;
pub const loco_div_max: u8 = 3;
pub const filter_factor: u32 = 2;
pub const filter_extra: u32 = 3;
pub const us_per_sec: u32 = 1_000_000;
pub const loco_hz_default: u32 = 32768;

/// Mirrors ra8_lvd_channel_map_t (ra8_lvd_internal.h).
pub const Map = extern struct {
    cmpcr: usize,
    cr0: usize,
    cr1: usize,
    sr: usize,
    fcr: usize,
    has_irq: bool,
};

/// Mirrors ra8_lvd_event_fn_t.
pub const EventFn = ?*const fn (ctx: ?*anyopaque, channel: u8) callconv(.c) void;

pub const State = struct {
    fn_shared: EventFn = null,
    ctx_shared: ?*anyopaque = null,
    chan_fn: [map_count]EventFn = .{ null, null, null, null },
    chan_ctx: [map_count]?*anyopaque = .{ null, null, null, null },
};

pub fn setSecurity(lvd: anytype, mask: u32) u16 {
    if ((mask & ~pvdsar_mask_all) != 0) return invalid_arg;
    lvd.write32(pvdsar_off, mask);
    return ok;
}

pub fn unlockN(lvd: anytype) u16 {
    lvd.write8(pvdlr_off, pvdlr_unlock);
    return ok;
}

pub fn relockN(lvd: anytype) u16 {
    lvd.write8(pvdlr_off, pvdlr_relock);
    return ok;
}

/// Channel id to map index; logs like RA8_RETURN_ON_ERROR on failure.
fn lookup(lvd: anytype, channel: u8, msg: [*:0]const u8, idx: *u8) u16 {
    const err = lvd.channelToIdx(channel, idx);
    if (err != ok) lvd.errVal(msg, err);
    return err;
}

pub fn enableElcEvent(lvd: anytype, channel: u8) u16 {
    var idx: u8 = 0;
    const err = lookup(lvd, channel, "lvd_enable_elc_event: bad channel", &idx);
    if (err != ok) return err;
    const map = lvd.map(idx);
    if (!map.has_irq) return not_supported;
    // HUM 8.7 p 315: clear DET first, then raise CMPE.
    lvd.write8(map.sr, lvd.read8(map.sr) & ~sr_det);
    lvd.cr0Rmw(&map, 0, cr0_cmpe);
    return ok;
}

pub fn disableElcEvent(lvd: anytype, channel: u8) u16 {
    var idx: u8 = 0;
    const err = lookup(lvd, channel, "lvd_disable_elc_event: bad channel", &idx);
    if (err != ok) return err;
    const map = lvd.map(idx);
    if (!map.has_irq) return not_supported;
    lvd.cr0Rmw(&map, cr0_cmpe, 0);
    return ok;
}

pub fn configureForStandby(lvd: anytype, channel: u8) u16 {
    var idx: u8 = 0;
    const err = lookup(lvd, channel, "lvd_configure_for_standby: bad channel", &idx);
    if (err != ok) return err;
    const map = lvd.map(idx);
    // HUM 8.5(1)/(2) p 311-312: filter off; m channels also clear RI + RN.
    const clr: u8 = if (map.has_irq) cr0_ri | cr0_rn else 0;
    lvd.cr0Rmw(&map, clr, cr0_dfdis);
    return ok;
}

pub fn cancelDeepStandbyPath(lvd: anytype) u16 {
    var i: u8 = 0;
    while (i < nmi_channel_count) : (i += 1) {
        const map = lvd.map(i);
        lvd.cr0Rmw(&map, cr0_ri, 0);
    }
    return ok;
}

/// HUM Table 8.4/8.6 step 8: "2s + 3" LOCO cycles, s = 2^(div+1), +1 us.
pub fn filterDelayUs(div: u8, loco_hz: u32) u32 {
    const safe: u5 = @intCast(@min(div, loco_div_max));
    const local_factor = @as(u32, 1) << (safe + 1);
    const cycles = filter_factor * local_factor + filter_extra;
    const hz = if (loco_hz != 0) loco_hz else loco_hz_default;
    return (cycles *% us_per_sec) / hz + 1;
}

pub fn attachHandler(state: *State, f: EventFn, ctx: ?*anyopaque) u16 {
    state.fn_shared = f;
    state.ctx_shared = ctx;
    return ok;
}

pub fn attachChannelHandler(state: *State, lvd: anytype, channel: u8, f: EventFn, ctx: ?*anyopaque) u16 {
    var idx: u8 = 0;
    const err = lookup(lvd, channel, "lvd_attach_channel_handler: bad channel", &idx);
    if (err != ok) return err;
    if (!lvd.map(idx).has_irq) return not_supported;
    state.chan_fn[idx] = f;
    state.chan_ctx[idx] = ctx;
    return ok;
}

/// Fires the per-channel handler (else the shared one) when DET latched,
/// then clears DET so the next crossing can latch (HUM 8.2.7 p 307).
pub fn dispatch(state: *const State, lvd: anytype, channel: u8) void {
    var idx: u8 = 0;
    if (lvd.channelToIdx(channel, &idx) != ok) return;
    const map = lvd.map(idx);
    if (!map.has_irq) return;
    if ((lvd.read8(map.sr) & sr_det) == 0) return;
    const chan_fn = state.chan_fn[idx];
    const f = if (chan_fn != null) chan_fn else state.fn_shared;
    const ctx = if (chan_fn != null) state.chan_ctx[idx] else state.ctx_shared;
    if (f) |cb| cb(ctx, channel);
    lvd.write8(map.sr, lvd.read8(map.sr) & ~sr_det);
}

// --- tests ---

const std = @import("std");
const ev = @This();

const Fake = struct {
    mem: [16]u8 = @splat(0),
    pvdlr: ?u8 = null,
    pvdsar: ?u32 = null,
    rmw_cr0: [4]usize = .{ 0, 0, 0, 0 },
    rmw_clr: [4]u8 = .{ 0, 0, 0, 0 },
    rmw_set: [4]u8 = .{ 0, 0, 0, 0 },
    rmw_calls: u8 = 0,
    errs: u8 = 0,

    pub fn read8(f: *Fake, addr: usize) u8 {
        return f.mem[addr];
    }
    pub fn write8(f: *Fake, addr: usize, value: u8) void {
        if (addr == ev.pvdlr_off) f.pvdlr = value else f.mem[addr] = value;
    }
    pub fn write32(f: *Fake, addr: usize, value: u32) void {
        std.debug.assert(addr == ev.pvdsar_off);
        f.pvdsar = value;
    }
    pub fn channelToIdx(_: *Fake, channel: u8, idx: *u8) u16 {
        idx.* = switch (channel) {
            1 => 0,
            2 => 1,
            4 => 2,
            5 => 3,
            else => return ev.invalid_arg,
        };
        return ev.ok;
    }
    pub fn map(_: *Fake, idx: u8) ev.Map {
        return .{ .cmpcr = 0, .cr0 = 8 + idx, .cr1 = 0, .sr = idx, .fcr = 0, .has_irq = idx < 2 };
    }
    pub fn cr0Rmw(f: *Fake, m: *const ev.Map, clr: u8, set: u8) void {
        f.rmw_cr0[f.rmw_calls] = m.cr0;
        f.rmw_clr[f.rmw_calls] = clr;
        f.rmw_set[f.rmw_calls] = set;
        f.rmw_calls += 1;
    }
    pub fn errVal(f: *Fake, _: [*:0]const u8, _: u16) void {
        f.errs += 1;
    }
};

var hits: u8 = 0;
var last_ctx: ?*anyopaque = null;
var last_channel: u8 = 0;

fn onEvent(ctx: ?*anyopaque, channel: u8) callconv(.c) void {
    hits += 1;
    last_ctx = ctx;
    last_channel = channel;
}

test "set_security rejects bits outside PVD1 and PVD2" {
    var f = Fake{};
    try std.testing.expectEqual(ev.invalid_arg, ev.setSecurity(&f, 0x4));
    try std.testing.expectEqual(@as(?u32, null), f.pvdsar);
    try std.testing.expectEqual(ev.ok, ev.setSecurity(&f, 0x3));
    try std.testing.expectEqual(@as(?u32, 0x3), f.pvdsar);
}

test "unlock writes 0 and relock writes 1 to PVDLR" {
    var f = Fake{};
    try std.testing.expectEqual(ev.ok, ev.unlockN(&f));
    try std.testing.expectEqual(@as(?u8, 0), f.pvdlr);
    try std.testing.expectEqual(ev.ok, ev.relockN(&f));
    try std.testing.expectEqual(@as(?u8, 1), f.pvdlr);
}

test "enable_elc_event clears DET then sets CMPE on an m channel" {
    var f = Fake{};
    f.mem[1] = 0x03;
    try std.testing.expectEqual(ev.ok, ev.enableElcEvent(&f, 2));
    try std.testing.expectEqual(@as(u8, 0x02), f.mem[1]);
    try std.testing.expectEqual(@as(usize, 9), f.rmw_cr0[0]);
    try std.testing.expectEqual(@as(u8, 0), f.rmw_clr[0]);
    try std.testing.expectEqual(ev.cr0_cmpe, f.rmw_set[0]);
}

test "event calls refuse n channels and log bad channels" {
    var f = Fake{};
    var s = ev.State{};
    try std.testing.expectEqual(ev.not_supported, ev.enableElcEvent(&f, 4));
    try std.testing.expectEqual(ev.not_supported, ev.disableElcEvent(&f, 5));
    try std.testing.expectEqual(ev.not_supported, ev.attachChannelHandler(&s, &f, 4, onEvent, null));
    try std.testing.expectEqual(@as(u8, 0), f.errs);
    try std.testing.expectEqual(ev.invalid_arg, ev.disableElcEvent(&f, 3));
    try std.testing.expectEqual(ev.invalid_arg, ev.configureForStandby(&f, 0));
    try std.testing.expectEqual(@as(u8, 2), f.errs);
    try std.testing.expectEqual(@as(u8, 0), f.rmw_calls);
}

test "disable_elc_event clears CMPE" {
    var f = Fake{};
    try std.testing.expectEqual(ev.ok, ev.disableElcEvent(&f, 1));
    try std.testing.expectEqual(ev.cr0_cmpe, f.rmw_clr[0]);
    try std.testing.expectEqual(@as(u8, 0), f.rmw_set[0]);
}

test "configure_for_standby clears RI and RN only on m channels" {
    var f = Fake{};
    try std.testing.expectEqual(ev.ok, ev.configureForStandby(&f, 1));
    try std.testing.expectEqual(ev.ok, ev.configureForStandby(&f, 5));
    try std.testing.expectEqual(ev.cr0_ri | ev.cr0_rn, f.rmw_clr[0]);
    try std.testing.expectEqual(@as(u8, 0), f.rmw_clr[1]);
    try std.testing.expectEqual(ev.cr0_dfdis, f.rmw_set[0]);
    try std.testing.expectEqual(ev.cr0_dfdis, f.rmw_set[1]);
}

test "cancel_deep_standby_path clears RI on both m channels" {
    var f = Fake{};
    try std.testing.expectEqual(ev.ok, ev.cancelDeepStandbyPath(&f));
    try std.testing.expectEqual(@as(u8, 2), f.rmw_calls);
    try std.testing.expectEqual(@as(usize, 8), f.rmw_cr0[0]);
    try std.testing.expectEqual(@as(usize, 9), f.rmw_cr0[1]);
    try std.testing.expectEqual(ev.cr0_ri, f.rmw_clr[1]);
}

test "filter_delay_us follows the HUM formula and clamps the divider" {
    // div 0: (2*2+3)=7 cycles at 32768 Hz -> 213 us, +1.
    try std.testing.expectEqual(@as(u32, 214), ev.filterDelayUs(0, 0));
    // div 3: (2*16+3)=35 cycles -> 1068 us, +1; div 9 clamps to 3.
    try std.testing.expectEqual(@as(u32, 1069), ev.filterDelayUs(3, 32768));
    try std.testing.expectEqual(@as(u32, 1069), ev.filterDelayUs(9, 0));
    try std.testing.expectEqual(@as(u32, 8), ev.filterDelayUs(0, 1_000_000));
}

test "dispatch prefers the channel handler and clears DET" {
    var f = Fake{};
    var s = ev.State{};
    var a: u8 = 0;
    var b: u8 = 0;
    hits = 0;
    _ = ev.attachHandler(&s, onEvent, &a);
    try std.testing.expectEqual(ev.ok, ev.attachChannelHandler(&s, &f, 1, onEvent, &b));
    f.mem[0] = 0x81;
    ev.dispatch(&s, &f, 1);
    try std.testing.expectEqual(@as(u8, 1), hits);
    try std.testing.expectEqual(@as(?*anyopaque, &b), last_ctx);
    try std.testing.expectEqual(@as(u8, 0x80), f.mem[0]);
    f.mem[1] = 0x01;
    ev.dispatch(&s, &f, 2);
    try std.testing.expectEqual(@as(?*anyopaque, &a), last_ctx);
    try std.testing.expectEqual(@as(u8, 2), last_channel);
}

test "dispatch ignores bad channels, n channels and an unlatched DET" {
    var f = Fake{};
    var s = ev.State{};
    hits = 0;
    _ = ev.attachHandler(&s, onEvent, null);
    ev.dispatch(&s, &f, 7);
    ev.dispatch(&s, &f, 4);
    ev.dispatch(&s, &f, 1);
    try std.testing.expectEqual(@as(u8, 0), hits);
    _ = ev.attachHandler(&s, null, null);
    f.mem[0] = 0x01;
    ev.dispatch(&s, &f, 1);
    try std.testing.expectEqual(@as(u8, 0), hits);
    try std.testing.expectEqual(@as(u8, 0), f.mem[0]);
}
