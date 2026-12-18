//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ULPT0/1 low-power timer (RA8FW-597). Pure: `regs`
//! reaches a channel's registers by offset at their real widths, `c`
//! reaches module stop and logging. Offsets follow r_ulpt_regs_t.

pub const ok: u16 = 0;
pub const err_invalid_arg: u16 = 0x103;
pub const err_hw_timeout: u16 = 0x203;
pub const err_null_ptr: u16 = 0x504;

pub const base0: usize = 0x40220000;
pub const stride: usize = 0x100;
pub const channel_count: u8 = 2;
pub const stop_poll_max: u32 = 0x40000;

const off_cnt: usize = 0x00; // u32
pub const off_cr: usize = 0x0C; // u8 from here on
pub const off_mr1: usize = 0x0D;
pub const off_mr2: usize = 0x0E;
const off_mr3: usize = 0x0F;
pub const off_ioc: usize = 0x10;

pub const cr_tstart: u8 = 0x01;
const cr_tcstf: u8 = 0x02;
pub const cr_tstop: u8 = 0x04;

/// `ra8_ulpt_event_fn_t`.
pub const Handler = ?*const fn (?*anyopaque, u8) callconv(.c) void;

/// MSTPE9 ULPT0, MSTPE8 ULPT1.
pub fn mstpId(channel: u8) u16 {
    return (4 << 8) | @as(u16, 9 - channel);
}

fn clearModes(regs: anytype, ch: u8) void {
    regs.write8(ch, off_mr1, 0);
    regs.write8(ch, off_mr2, 0);
    regs.write8(ch, off_mr3, 0);
}

pub fn init(regs: anytype, c: anytype) u16 {
    for (0..channel_count) |i| {
        const ch: u8 = @intCast(i);
        const err = c.mstpEnable(mstpId(ch));
        if (err != ok) {
            c.fail("ulpt_init: mstp enable", err);
            return err;
        }
        regs.write8(ch, off_cr, 0);
        clearModes(regs, ch);
        regs.write8(ch, off_ioc, 0);
        regs.write32(ch, off_cnt, 0);
    }
    c.info("ulpt_init");
    return ok;
}

pub fn start(regs: anytype, c: anytype, channel: u8, period: u32) u16 {
    if (channel >= channel_count) return err_invalid_arg;
    regs.write8(channel, off_cr, 0);
    clearModes(regs, channel); // timer mode, TCK1 = 0 picks ULPTLCLK
    regs.write32(channel, off_cnt, period);
    regs.write8(channel, off_cr, cr_tstart);
    c.infoVal("start channel", channel);
    return ok;
}

/// Request a stop, then wait for TCSTF low via `regs.eval` (ra8_hw_wait_flag_clear8).
pub fn stop(regs: anytype, channel: u8) u16 {
    if (channel >= channel_count) return err_invalid_arg;
    regs.write8(channel, off_cr, cr_tstop);
    regs.write8(channel, off_cr, 0);
    for (0..stop_poll_max) |iter| {
        const cond = regs.read8(channel, off_cr) & cr_tcstf == 0;
        if (regs.eval(channel, off_cr, @intCast(iter), cond)) return ok;
    }
    return err_hw_timeout;
}

pub fn deinit(regs: anytype, c: anytype, channel: u8) u16 {
    if (channel >= channel_count) return err_invalid_arg;
    regs.write8(channel, off_cr, 0);
    return c.mstpDisable(mstpId(channel));
}

pub fn setPeriod(regs: anytype, channel: u8, period: u32) u16 {
    if (channel >= channel_count) return err_invalid_arg;
    regs.write32(channel, off_cnt, period);
    return ok;
}

pub fn getStatus(regs: anytype, c: anytype, channel: u8, out: ?*u8) u16 {
    const p = out orelse {
        c.err("out_mask must not be nullptr");
        return err_null_ptr;
    };
    if (channel >= channel_count) return err_invalid_arg;
    p.* = regs.read8(channel, off_cr);
    return ok;
}

pub fn dispatch(handler: Handler, ctx: ?*anyopaque, channel: u8) void {
    if (channel >= channel_count) return;
    if (handler) |f| f(ctx, channel);
}

pub fn enterStop(c: anytype, channel: u8) u16 {
    if (channel >= channel_count) return err_invalid_arg;
    return c.mstpDisable(mstpId(channel));
}

pub fn exitStop(c: anytype, channel: u8) u16 {
    if (channel >= channel_count) return err_invalid_arg;
    return c.mstpEnable(mstpId(channel));
}

// --- tests ---

const std = @import("std");
const ulpt = @This();

/// Two 20-byte channel banks; ULPTCR reads keep TCSTF set for `busy` reads.
const Regs = struct {
    mem: [2][20]u8 = @splat(@as([20]u8, @splat(0xEE))),
    cnt: [2]u32 = .{ 0xDEAD, 0xBEEF },
    busy: u32 = 0,
    writes: u32 = 0,
    force_eval: ?bool = null,
    eval_calls: u32 = 0,

    pub fn read8(self: *Regs, ch: u8, off: usize) u8 {
        if (off == ulpt.off_cr and self.busy > 0) {
            self.busy -= 1;
            return self.mem[ch][off] | ulpt.cr_tcstf;
        }
        return self.mem[ch][off];
    }
    pub fn write8(self: *Regs, ch: u8, off: usize, v: u8) void {
        self.mem[ch][off] = v;
        self.writes += 1;
    }
    pub fn write32(self: *Regs, ch: u8, off: usize, v: u32) void {
        std.debug.assert(off == ulpt.off_cnt);
        self.cnt[ch] = v;
        self.writes += 1;
    }
    pub fn eval(self: *Regs, _: u8, _: usize, _: u32, cond: bool) bool {
        self.eval_calls += 1;
        return self.force_eval orelse cond;
    }
};

const Svc = struct {
    enable_err: u16 = 0,
    fail_on: u16 = 0xFFFF,
    enabled: [2]u16 = .{ 0, 0 },
    enables: usize = 0,
    disabled: u16 = 0,
    last: [*:0]const u8 = "",
    info_val: u32 = 0xFF,

    pub fn mstpEnable(self: *Svc, id: u16) u16 {
        if (id == self.fail_on) return self.enable_err;
        if (self.enables < 2) self.enabled[self.enables] = id;
        self.enables += 1;
        return 0;
    }
    pub fn mstpDisable(self: *Svc, id: u16) u16 {
        self.disabled = id;
        return 0;
    }
    pub fn info(self: *Svc, msg: [*:0]const u8) void {
        self.last = msg;
    }
    pub fn infoVal(self: *Svc, _: [*:0]const u8, v: u32) void {
        self.info_val = v;
    }
    pub fn err(self: *Svc, msg: [*:0]const u8) void {
        self.last = msg;
    }
    pub fn fail(self: *Svc, msg: [*:0]const u8, _: u16) void {
        self.last = msg;
    }
};

test "mstpId picks MSTPE9 for ULPT0 and MSTPE8 for ULPT1" {
    try std.testing.expectEqual(@as(u16, 0x409), ulpt.mstpId(0));
    try std.testing.expectEqual(@as(u16, 0x408), ulpt.mstpId(1));
}

test "init clocks and clears both channels" {
    var r = Regs{};
    var c = Svc{};
    try std.testing.expectEqual(ulpt.ok, ulpt.init(&r, &c));
    try std.testing.expectEqual([2]u16{ 0x409, 0x408 }, c.enabled);
    for (0..2) |ch| {
        for ([_]usize{ ulpt.off_cr, ulpt.off_mr1, ulpt.off_mr2, ulpt.off_mr3, ulpt.off_ioc }) |off| {
            try std.testing.expectEqual(@as(u8, 0), r.mem[ch][off]);
        }
        try std.testing.expectEqual(@as(u32, 0), r.cnt[ch]);
    }
    try std.testing.expectEqualStrings("ulpt_init", std.mem.span(c.last));
}

test "init stops at the channel whose clock fails" {
    var r = Regs{};
    var c = Svc{ .enable_err = 0x201, .fail_on = 0x408 };
    try std.testing.expectEqual(@as(u16, 0x201), ulpt.init(&r, &c));
    try std.testing.expectEqual(@as(u32, 0), r.cnt[0]);
    try std.testing.expectEqual(@as(u32, 0xBEEF), r.cnt[1]);
    try std.testing.expectEqualStrings("ulpt_init: mstp enable", std.mem.span(c.last));
}

test "start loads the period and sets TSTART" {
    var r = Regs{};
    var c = Svc{};
    try std.testing.expectEqual(ulpt.err_invalid_arg, ulpt.start(&r, &c, 2, 5));
    try std.testing.expectEqual(@as(u32, 0), r.writes);
    try std.testing.expectEqual(ulpt.ok, ulpt.start(&r, &c, 1, 32768));
    try std.testing.expectEqual(@as(u32, 32768), r.cnt[1]);
    try std.testing.expectEqual(ulpt.cr_tstart, r.mem[1][ulpt.off_cr]);
    try std.testing.expectEqual(@as(u8, 0), r.mem[1][ulpt.off_mr3]);
    try std.testing.expectEqual(@as(u32, 1), c.info_val);
}

test "stop waits for TCSTF to clear" {
    var r = Regs{ .busy = 4 };
    try std.testing.expectEqual(ulpt.ok, ulpt.stop(&r, 0));
    try std.testing.expectEqual(@as(u8, 0), r.mem[0][ulpt.off_cr]);
    try std.testing.expectEqual(ulpt.err_invalid_arg, ulpt.stop(&r, 2));
}

test "stop times out when the counter never halts" {
    var r = Regs{ .busy = ulpt.stop_poll_max };
    try std.testing.expectEqual(ulpt.err_hw_timeout, ulpt.stop(&r, 1));
}

test "deinit, enterStop and exitStop drive module stop" {
    var r = Regs{};
    var c = Svc{};
    try std.testing.expectEqual(ulpt.ok, ulpt.deinit(&r, &c, 1));
    try std.testing.expectEqual(@as(u16, 0x408), c.disabled);
    try std.testing.expectEqual(@as(u8, 0), r.mem[1][ulpt.off_cr]);
    try std.testing.expectEqual(ulpt.ok, ulpt.enterStop(&c, 0));
    try std.testing.expectEqual(@as(u16, 0x409), c.disabled);
    try std.testing.expectEqual(ulpt.ok, ulpt.exitStop(&c, 1));
    try std.testing.expectEqual(@as(u16, 0x408), c.enabled[0]);
    try std.testing.expectEqual(ulpt.err_invalid_arg, ulpt.deinit(&r, &c, 2));
    try std.testing.expectEqual(ulpt.err_invalid_arg, ulpt.enterStop(&c, 2));
    try std.testing.expectEqual(ulpt.err_invalid_arg, ulpt.exitStop(&c, 9));
}

test "setPeriod writes only the counter" {
    var r = Regs{};
    try std.testing.expectEqual(ulpt.ok, ulpt.setPeriod(&r, 0, 77));
    try std.testing.expectEqual(@as(u32, 77), r.cnt[0]);
    try std.testing.expectEqual(@as(u32, 1), r.writes);
    try std.testing.expectEqual(ulpt.err_invalid_arg, ulpt.setPeriod(&r, 2, 1));
}

test "getStatus checks out_mask before the channel" {
    var r = Regs{};
    var c = Svc{};
    var m: u8 = 0;
    try std.testing.expectEqual(ulpt.err_null_ptr, ulpt.getStatus(&r, &c, 9, null));
    try std.testing.expectEqualStrings("out_mask must not be nullptr", std.mem.span(c.last));
    try std.testing.expectEqual(ulpt.err_invalid_arg, ulpt.getStatus(&r, &c, 2, &m));
    r.mem[1][ulpt.off_cr] = 0x03;
    try std.testing.expectEqual(ulpt.ok, ulpt.getStatus(&r, &c, 1, &m));
    try std.testing.expectEqual(@as(u8, 0x03), m);
}

var seen: u8 = 0xFF;
var seen_ctx: ?*anyopaque = null;
fn onEvent(ctx: ?*anyopaque, ch: u8) callconv(.c) void {
    seen = ch;
    seen_ctx = ctx;
}

test "dispatch calls the handler for a valid channel only" {
    var token: u8 = 0;
    ulpt.dispatch(null, null, 0);
    ulpt.dispatch(&onEvent, &token, 2);
    try std.testing.expectEqual(@as(u8, 0xFF), seen);
    ulpt.dispatch(&onEvent, &token, 1);
    try std.testing.expectEqual(@as(u8, 1), seen);
    try std.testing.expect(seen_ctx == @as(?*anyopaque, &token));
}

test "stop honours Regs.eval override over raw TCSTF" {
    var r_ok = Regs{ .busy = ulpt.stop_poll_max, .force_eval = true };
    try std.testing.expectEqual(ulpt.ok, ulpt.stop(&r_ok, 0));
    try std.testing.expectEqual(@as(u32, 1), r_ok.eval_calls);

    var r_fail = Regs{ .busy = 0, .force_eval = false };
    try std.testing.expectEqual(ulpt.err_hw_timeout, ulpt.stop(&r_fail, 0));
    try std.testing.expectEqual(ulpt.stop_poll_max, r_fail.eval_calls);
}
