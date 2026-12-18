//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! gPTP timer driver (RA8FW-589, was ra8_eth_gptp.c). Pure: the GPTP block
//! comes in through a `regs` value (32-bit read/write by offset) and MSTP
//! and logging through an `ops` value. HUM Ch 35 p 1926..1947.

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const not_initialized: u16 = 0x10F;
pub const out_of_range: u16 = 0x208;
pub const null_ptr: u16 = 0x504;

pub const base_addr: usize = 0x403E_0000;
pub const off_ipv: usize = 0x00;
pub const off_tmec: usize = 0x10;
pub const off_tmdc: usize = 0x14;
pub const timer_base: usize = 0x20;
pub const timer_stride: usize = 0x40;
const t_tivc: usize = 0x00;
pub const t_tovcl: usize = 0x10;
pub const t_tovcm: usize = 0x14;
pub const t_tovcu: usize = 0x18;
pub const t_avtpl: usize = 0x20;
pub const t_avtpu: usize = 0x24;
pub const t_gptpl: usize = 0x30;
pub const t_gptpm: usize = 0x34;
const t_gptpu: usize = 0x38;

pub const timer_count: u8 = 2;
/// MSTPC30: the Layer-3 Ethernet Switch domain that holds GPTP.
pub const mstp_eswm: u16 = (2 << 8) | 30;
pub const ns_per_sec: u64 = 1_000_000_000;
pub const nsec_max: u32 = 999_999_999;
pub const sec_max: u64 = 0xFFFF_FFFF_FFFF;
const subns_shift = 27; // PTPTIVCt.TIV is 5.27 fixed point
const mask_nsec: u32 = 0x3FFF_FFFF;
const mask_sec_u: u32 = 0xFFFF;

const not_init_msg = "ra8_eth_gptp_init has not run";

fn timerOff(timer: u8, reg: usize) usize {
    return timer_base + timer_stride * @as(usize, timer) + reg;
}

/// TIV = round(1e9 * 2^27 / clk_hz) (HUM 35.3.2.3 p 1928).
pub fn tivFromHz(clk_hz: u32) error{ InvalidArg, OutOfRange }!u32 {
    if (clk_hz == 0) return error.InvalidArg;
    const tiv = ((ns_per_sec << subns_shift) + clk_hz / 2) / clk_hz;
    if (tiv > 0xFFFF_FFFF) return error.OutOfRange;
    return @intCast(tiv);
}

pub fn tivCode(r: error{ InvalidArg, OutOfRange }!u32) u16 {
    _ = r catch |e| return if (e == error.InvalidArg) invalid_arg else out_of_range;
    return ok;
}

fn stop(regs: anytype, timer: u8) void {
    regs.write32(off_tmdc, @as(u32, 1) << @intCast(timer));
}

/// U then M then L: the L write commits the 78-bit offset (HUM p 1944).
fn writeOffset(regs: anytype, timer: u8, sec: u64, nsec: u32) void {
    regs.write32(timerOff(timer, t_tovcu), @as(u32, @truncate(sec >> 32)) & mask_sec_u);
    regs.write32(timerOff(timer, t_tovcm), @truncate(sec));
    regs.write32(timerOff(timer, t_tovcl), nsec & mask_nsec);
}

fn resetTimers(regs: anytype, tiv: u32) void {
    var t: u8 = 0;
    while (t < timer_count) : (t += 1) {
        stop(regs, t);
        regs.write32(timerOff(t, t_tivc), tiv);
        writeOffset(regs, t, 0, 0);
    }
}

pub const Time = struct { sec: u64, nsec: u32 };

/// The configured flag guards every register access: with MSTPC30 still set
/// a GPTP access bus-faults. It survives a module stop; only deinit clears it.
pub const State = struct {
    configured: bool = false,

    fn guard(s: *const State, ops: anytype) ?u16 {
        if (s.configured) return null;
        ops.logError(not_init_msg);
        return not_initialized;
    }

    fn guardTimer(s: *const State, ops: anytype, timer: u8) ?u16 {
        if (s.guard(ops)) |e| return e;
        if (timer >= timer_count) return invalid_arg;
        return null;
    }

    pub fn init(s: *State, regs: anytype, ops: anytype, clk_hz: u32) u16 {
        const tiv = tivFromHz(clk_hz) catch |e| {
            const code = tivCode(e);
            ops.fail("gptp_init: clk_hz", code);
            return code;
        };
        const m = ops.mstpEnable(mstp_eswm);
        if (m != ok) {
            ops.fail("gptp_init: mstp enable", m);
            return m;
        }
        resetTimers(regs, tiv);
        s.configured = true;
        ops.logInfo("gptp_init");
        return ok;
    }

    pub fn deinit(s: *State, regs: anytype, ops: anytype) u16 {
        if (s.guard(ops)) |e| return e;
        resetTimers(regs, 0);
        s.configured = false;
        return ops.mstpDisable(mstp_eswm);
    }

    pub fn ipVersion(s: *const State, regs: anytype, ops: anytype, out: *u32) u16 {
        if (s.guard(ops)) |e| return e;
        out.* = regs.read32(off_ipv);
        return ok;
    }

    pub fn enable(s: *const State, regs: anytype, ops: anytype, timer: u8) u16 {
        if (s.guardTimer(ops, timer)) |e| return e;
        regs.write32(off_tmec, @as(u32, 1) << @intCast(timer));
        return ok;
    }

    pub fn disable(s: *const State, regs: anytype, ops: anytype, timer: u8) u16 {
        if (s.guardTimer(ops, timer)) |e| return e;
        stop(regs, timer);
        return ok;
    }

    pub fn isEnabled(s: *const State, regs: anytype, ops: anytype, timer: u8, out: *bool) u16 {
        if (s.guardTimer(ops, timer)) |e| return e;
        out.* = (regs.read32(off_tmec) >> @intCast(timer)) & 1 != 0;
        return ok;
    }

    pub fn setIncrement(s: *const State, regs: anytype, ops: anytype, timer: u8, tiv: u32) u16 {
        if (s.guardTimer(ops, timer)) |e| return e;
        if (tiv == 0) return invalid_arg;
        regs.write32(timerOff(timer, t_tivc), tiv);
        return ok;
    }

    pub fn getIncrement(s: *const State, regs: anytype, ops: anytype, timer: u8, out: *u32) u16 {
        if (s.guardTimer(ops, timer)) |e| return e;
        out.* = regs.read32(timerOff(timer, t_tivc));
        return ok;
    }

    pub fn setOffset(s: *const State, regs: anytype, ops: anytype, timer: u8, sec: u64, nsec: u32) u16 {
        if (s.guardTimer(ops, timer)) |e| return e;
        if (sec > sec_max or nsec > nsec_max) return invalid_arg;
        writeOffset(regs, timer, sec, nsec);
        return ok;
    }

    /// Reads L first: that read latches M and U (HUM Figure 35.7 p 1946).
    pub fn time(s: *const State, regs: anytype, ops: anytype, timer: u8, out: *Time) u16 {
        if (s.guardTimer(ops, timer)) |e| return e;
        const nsec = regs.read32(timerOff(timer, t_gptpl)) & mask_nsec;
        const lo: u64 = regs.read32(timerOff(timer, t_gptpm));
        const hi: u64 = regs.read32(timerOff(timer, t_gptpu)) & mask_sec_u;
        out.* = .{ .sec = (hi << 32) | lo, .nsec = nsec };
        return ok;
    }

    /// Reads L first: that read latches U (HUM Figure 35.6 p 1945).
    pub fn avtpNs(s: *const State, regs: anytype, ops: anytype, timer: u8, out: *u64) u16 {
        if (s.guardTimer(ops, timer)) |e| return e;
        const lo: u64 = regs.read32(timerOff(timer, t_avtpl));
        const hi: u64 = regs.read32(timerOff(timer, t_avtpu));
        out.* = (hi << 32) | lo;
        return ok;
    }

    pub fn enterStop(s: *const State, regs: anytype, ops: anytype) u16 {
        if (s.guard(ops)) |e| return e;
        var t: u8 = 0;
        while (t < timer_count) : (t += 1) stop(regs, t);
        return ops.mstpDisable(mstp_eswm);
    }

    pub fn exitStop(s: *const State, ops: anytype) u16 {
        if (s.guard(ops)) |e| return e;
        return ops.mstpEnable(mstp_eswm);
    }
};

// --- tests ---

const std = @import("std");
const g = @This();

/// The GPTP block as words; records every write in order.
const Regs = struct {
    mem: [0x40]u32 = @splat(0),
    log: [32][2]u32 = undefined,
    n: usize = 0,
    reads: [4]usize = undefined,
    nr: usize = 0,

    pub fn read32(self: *Regs, off: usize) u32 {
        if (self.nr < self.reads.len) self.reads[self.nr] = off;
        self.nr += 1;
        return self.mem[off / 4];
    }
    pub fn write32(self: *Regs, off: usize, v: u32) void {
        if (self.n < self.log.len) self.log[self.n] = .{ @intCast(off), v };
        self.n += 1;
        self.mem[off / 4] = v;
    }
};

const Ops = struct {
    mstp_err: u16 = 0,
    on: usize = 0,
    off: usize = 0,
    err: ?[]const u8 = null,
    fail_code: u16 = 0,
    info: usize = 0,

    pub fn mstpEnable(self: *Ops, id: u16) u16 {
        std.debug.assert(id == g.mstp_eswm);
        self.on += 1;
        return self.mstp_err;
    }
    pub fn mstpDisable(self: *Ops, id: u16) u16 {
        std.debug.assert(id == g.mstp_eswm);
        self.off += 1;
        return 0x55;
    }
    pub fn logError(self: *Ops, msg: [*:0]const u8) void {
        self.err = std.mem.span(msg);
    }
    pub fn logInfo(self: *Ops, _: [*:0]const u8) void {
        self.info += 1;
    }
    pub fn fail(self: *Ops, msg: [*:0]const u8, code: u16) void {
        self.err = std.mem.span(msg);
        self.fail_code = code;
    }
};

fn ready(r: *Regs, o: *Ops) g.State {
    var s = g.State{};
    std.debug.assert(s.init(r, o, 250_000_000) == g.ok);
    r.n = 0;
    r.nr = 0;
    return s;
}

test "timer offsets follow the 0x20 + 0x40 x t layout" {
    try std.testing.expectEqual(@as(usize, 0x20), g.timerOff(0, g.t_tivc));
    try std.testing.expectEqual(@as(usize, 0x98), g.timerOff(1, g.t_gptpu));
    try std.testing.expectEqual(@as(u16, 0x21E), g.mstp_eswm);
}

test "tivFromHz rounds 1e9 * 2^27 / clk" {
    try std.testing.expectEqual(@as(u32, 4 << 27), try g.tivFromHz(250_000_000));
    try std.testing.expectEqual(@as(u32, 447392427), try g.tivFromHz(300_000_000));
    try std.testing.expectError(error.InvalidArg, g.tivFromHz(0));
    try std.testing.expectError(error.OutOfRange, g.tivFromHz(31_250_000));
    try std.testing.expectEqual(g.invalid_arg, g.tivCode(g.tivFromHz(0)));
    try std.testing.expectEqual(g.out_of_range, g.tivCode(g.tivFromHz(1)));
}

test "init stops each timer, sets TIV and commits a zero offset U, M, L" {
    var r = Regs{};
    var o = Ops{};
    var s = g.State{};
    try std.testing.expectEqual(g.ok, s.init(&r, &o, 250_000_000));
    try std.testing.expect(s.configured);
    try std.testing.expectEqual(@as(usize, 10), r.n);
    try std.testing.expectEqual([2]u32{ 0x14, 1 }, r.log[0]);
    try std.testing.expectEqual([2]u32{ 0x20, 4 << 27 }, r.log[1]);
    try std.testing.expectEqual([2]u32{ 0x38, 0 }, r.log[2]);
    try std.testing.expectEqual([2]u32{ 0x34, 0 }, r.log[3]);
    try std.testing.expectEqual([2]u32{ 0x30, 0 }, r.log[4]);
    try std.testing.expectEqual([2]u32{ 0x14, 2 }, r.log[5]);
    try std.testing.expectEqual([2]u32{ 0x60, 4 << 27 }, r.log[6]);
    try std.testing.expectEqual(@as(usize, 1), o.info);
}

test "init failures touch no register" {
    var r = Regs{};
    var o = Ops{};
    var s = g.State{};
    try std.testing.expectEqual(g.invalid_arg, s.init(&r, &o, 0));
    try std.testing.expectEqualStrings("gptp_init: clk_hz", o.err.?);
    try std.testing.expectEqual(@as(usize, 0), o.on);
    o = .{ .mstp_err = 0x201 };
    try std.testing.expectEqual(@as(u16, 0x201), s.init(&r, &o, 250_000_000));
    try std.testing.expectEqualStrings("gptp_init: mstp enable", o.err.?);
    try std.testing.expect(!s.configured);
    try std.testing.expectEqual(@as(usize, 0), r.n);
}

test "every entry point but init refuses before init" {
    var r = Regs{};
    var o = Ops{};
    var s = g.State{};
    var w: u32 = 0;
    var b = false;
    var t: g.Time = undefined;
    var ns: u64 = 0;
    try std.testing.expectEqual(g.not_initialized, s.deinit(&r, &o));
    try std.testing.expectEqualStrings("ra8_eth_gptp_init has not run", o.err.?);
    try std.testing.expectEqual(g.not_initialized, s.ipVersion(&r, &o, &w));
    try std.testing.expectEqual(g.not_initialized, s.enable(&r, &o, 0));
    try std.testing.expectEqual(g.not_initialized, s.disable(&r, &o, 0));
    try std.testing.expectEqual(g.not_initialized, s.isEnabled(&r, &o, 0, &b));
    try std.testing.expectEqual(g.not_initialized, s.setIncrement(&r, &o, 0, 1));
    try std.testing.expectEqual(g.not_initialized, s.getIncrement(&r, &o, 0, &w));
    try std.testing.expectEqual(g.not_initialized, s.setOffset(&r, &o, 0, 0, 0));
    try std.testing.expectEqual(g.not_initialized, s.time(&r, &o, 0, &t));
    try std.testing.expectEqual(g.not_initialized, s.avtpNs(&r, &o, 0, &ns));
    try std.testing.expectEqual(g.not_initialized, s.enterStop(&r, &o));
    try std.testing.expectEqual(g.not_initialized, s.exitStop(&o));
    try std.testing.expectEqual(@as(usize, 0), r.n + r.nr);
}

test "a timer index past 1 is invalid_arg" {
    var r = Regs{};
    var o = Ops{};
    const s = ready(&r, &o);
    var w: u32 = 0;
    try std.testing.expectEqual(g.invalid_arg, s.enable(&r, &o, 2));
    try std.testing.expectEqual(g.invalid_arg, s.getIncrement(&r, &o, 2, &w));
    try std.testing.expectEqual(@as(usize, 0), r.n + r.nr);
}

test "enable, disable and is_enabled use the TE bit per timer" {
    var r = Regs{};
    var o = Ops{};
    const s = ready(&r, &o);
    var b = false;
    try std.testing.expectEqual(g.ok, s.enable(&r, &o, 1));
    try std.testing.expectEqual([2]u32{ 0x10, 2 }, r.log[0]);
    try std.testing.expectEqual(g.ok, s.isEnabled(&r, &o, 1, &b));
    try std.testing.expect(b);
    try std.testing.expectEqual(g.ok, s.isEnabled(&r, &o, 0, &b));
    try std.testing.expect(!b);
    try std.testing.expectEqual(g.ok, s.disable(&r, &o, 1));
    try std.testing.expectEqual([2]u32{ 0x14, 2 }, r.log[1]);
}

test "increment set and get, zero refused" {
    var r = Regs{};
    var o = Ops{};
    const s = ready(&r, &o);
    var w: u32 = 0;
    try std.testing.expectEqual(g.invalid_arg, s.setIncrement(&r, &o, 1, 0));
    try std.testing.expectEqual(g.ok, s.setIncrement(&r, &o, 1, 0x1234));
    try std.testing.expectEqual(g.ok, s.getIncrement(&r, &o, 1, &w));
    try std.testing.expectEqual(@as(u32, 0x1234), w);
    try std.testing.expectEqual(@as(usize, 0x60), r.reads[0]);
}

test "set_offset splits 48-bit seconds and range-checks" {
    var r = Regs{};
    var o = Ops{};
    const s = ready(&r, &o);
    try std.testing.expectEqual(g.invalid_arg, s.setOffset(&r, &o, 0, g.sec_max + 1, 0));
    try std.testing.expectEqual(g.invalid_arg, s.setOffset(&r, &o, 0, 0, g.nsec_max + 1));
    try std.testing.expectEqual(@as(usize, 0), r.n);
    try std.testing.expectEqual(g.ok, s.setOffset(&r, &o, 1, 0xABCD_1234_5678, 999_999_999));
    try std.testing.expectEqual([2]u32{ 0x78, 0xABCD }, r.log[0]);
    try std.testing.expectEqual([2]u32{ 0x74, 0x1234_5678 }, r.log[1]);
    try std.testing.expectEqual([2]u32{ 0x70, 999_999_999 }, r.log[2]);
}

test "get_time reads L first and masks the fields" {
    var r = Regs{};
    var o = Ops{};
    const s = ready(&r, &o);
    r.mem[0x50 / 4] = 0xC000_0005;
    r.mem[0x54 / 4] = 0x8765_4321;
    r.mem[0x58 / 4] = 0xFFFF_0042;
    var t: g.Time = undefined;
    try std.testing.expectEqual(g.ok, s.time(&r, &o, 0, &t));
    try std.testing.expectEqual(@as(u32, 5), t.nsec);
    try std.testing.expectEqual(@as(u64, 0x42_8765_4321), t.sec);
    try std.testing.expectEqual([3]usize{ 0x50, 0x54, 0x58 }, r.reads[0..3].*);
}

test "get_avtp_ns reads L then U" {
    var r = Regs{};
    var o = Ops{};
    const s = ready(&r, &o);
    r.mem[0x80 / 4] = 0x1111_2222;
    r.mem[0x84 / 4] = 0x3;
    var ns: u64 = 0;
    try std.testing.expectEqual(g.ok, s.avtpNs(&r, &o, 1, &ns));
    try std.testing.expectEqual(@as(u64, 0x3_1111_2222), ns);
    try std.testing.expectEqual([2]usize{ 0x80, 0x84 }, r.reads[0..2].*);
}

test "stop keeps the configuration; deinit zeroes it and gates MSTP" {
    var r = Regs{};
    var o = Ops{};
    var s = ready(&r, &o);
    var w: u32 = 0;
    r.mem[0] = 0x0100_0000;
    try std.testing.expectEqual(g.ok, s.ipVersion(&r, &o, &w));
    try std.testing.expectEqual(@as(u32, 0x0100_0000), w);
    try std.testing.expectEqual(@as(u16, 0x55), s.enterStop(&r, &o));
    try std.testing.expectEqual(@as(usize, 2), r.n);
    try std.testing.expect(s.configured);
    try std.testing.expectEqual(g.ok, s.exitStop(&o));
    r.n = 0;
    try std.testing.expectEqual(@as(u16, 0x55), s.deinit(&r, &o));
    try std.testing.expect(!s.configured);
    try std.testing.expectEqual([2]u32{ 0x20, 0 }, r.log[1]);
    try std.testing.expectEqual(@as(usize, 2), o.off);
}
