//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! MIPI DSI-2 lane and clock controls (RA8FW-643): soft reset, HS clock
//! start/stop, ULPS enter/exit and the bounded poll helper, ported from
//! ra8_mipi_dsi.c. Registers go through a `dsi` ops value (offsets from
//! the DSI base) and the lane-state flags through `Flags`, so host tests
//! can use a fake register file.

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const hw_timeout: u16 = 0x203;

const off_hsclksetr: u16 = 0x104;
const off_ulpscr: u16 = 0x10C;
pub const off_rstcr: u16 = 0x110;
pub const off_plsr: u16 = 0x320;

pub const rstcr_swrst: u32 = 1 << 0;
const hsclk_start: u32 = 1 << 0;
const hsclk_continuous: u32 = 1 << 1;
const ulpscr_clent: u32 = 1 << 24;
const ulpscr_clexit: u32 = 1 << 25;
const ulpscr_dlent: u32 = 1 << 28;
const ulpscr_dlexit: u32 = 1 << 29;
const plsr_cllp2hs: u32 = 1 << 26;
const plsr_clhs2lp: u32 = 1 << 27;

const lane_none: u8 = 0;
const lane_clock: u8 = 1 << 0;
const lane_data: u8 = 1 << 1;
const busy_loop_max: u32 = 100_000;

/// The driver's software lane state (owned by the C-ABI layer).
pub const Flags = struct {
    continuous_clock: *bool,
    clock_ulps: *bool,
    data_ulps: *bool,
};

/// Polls `src.read()` until `(value & mask) == expect` or the cap runs out.
pub fn waitEq(src: anytype, mask: u32, expect: u32) u16 {
    var i: u32 = 0;
    while (i < busy_loop_max) : (i += 1) {
        if (src.read() & mask == expect) return ok;
    }
    return hw_timeout;
}

fn RegReader(comptime Dsi: type) type {
    return struct {
        dsi: Dsi,
        off: u16,
        pub fn read(r: @This()) u32 {
            return r.dsi.read32(r.off);
        }
    };
}

fn waitPlsr(dsi: anytype, bit: u32) u16 {
    const reader = RegReader(@TypeOf(dsi)){ .dsi = dsi, .off = off_plsr };
    return waitEq(reader, bit, bit);
}

pub fn softReset(dsi: anytype) u16 {
    dsi.write32(off_rstcr, rstcr_swrst);
    dsi.write32(off_rstcr, 0);
    return ok;
}

pub fn hsClockStart(dsi: anytype, flags: Flags) u16 {
    var hsclk = hsclk_start;
    if (flags.continuous_clock.*) hsclk |= hsclk_continuous;
    dsi.write32(off_hsclksetr, hsclk);
    return waitPlsr(dsi, plsr_cllp2hs);
}

pub fn hsClockStop(dsi: anytype) u16 {
    dsi.write32(off_hsclksetr, 0);
    return waitPlsr(dsi, plsr_clhs2lp);
}

pub fn ulpsEnter(dsi: anytype, flags: Flags, lanes: u8) u16 {
    if (lanes == lane_none) return invalid_arg;
    if (lanes & lane_clock != 0 and flags.continuous_clock.*) {
        dsi.errMsg("ulps_enter: clock lane + continuous mode rejected");
        return invalid_arg;
    }
    var ulpscr: u32 = 0;
    if (lanes & lane_data != 0 and !flags.data_ulps.*) {
        ulpscr |= ulpscr_dlent;
        flags.data_ulps.* = true;
    }
    if (lanes & lane_clock != 0 and !flags.clock_ulps.*) {
        ulpscr |= ulpscr_clent;
        flags.clock_ulps.* = true;
    }
    dsi.write32(off_ulpscr, ulpscr);
    return ok;
}

pub fn ulpsExit(dsi: anytype, flags: Flags, lanes: u8) u16 {
    if (lanes == lane_none) return invalid_arg;
    var ulpscr: u32 = 0;
    if (lanes & lane_data != 0 and flags.data_ulps.*) {
        ulpscr |= ulpscr_dlexit;
        flags.data_ulps.* = false;
    }
    if (lanes & lane_clock != 0 and flags.clock_ulps.*) {
        ulpscr |= ulpscr_clexit;
        flags.clock_ulps.* = false;
    }
    dsi.write32(off_ulpscr, ulpscr);
    return ok;
}

// --- tests ---

const std = @import("std");
const ln = @This();

const Fake = struct {
    regs: [0x400 / 4]u32 = @splat(0),
    writes: [8]struct { off: u16, value: u32 } = undefined,
    n: usize = 0,
    errs: u8 = 0,

    pub fn read32(f: *Fake, off: u16) u32 {
        return f.regs[off / 4];
    }
    pub fn write32(f: *Fake, off: u16, value: u32) void {
        f.regs[off / 4] = value;
        if (f.n < f.writes.len) f.writes[f.n] = .{ .off = off, .value = value };
        f.n += 1;
    }
    pub fn errMsg(f: *Fake, _: [*:0]const u8) void {
        f.errs += 1;
    }
};

const State = struct {
    cont: bool = false,
    clk: bool = false,
    dat: bool = false,
    fn flags(s: *State) ln.Flags {
        return .{ .continuous_clock = &s.cont, .clock_ulps = &s.clk, .data_ulps = &s.dat };
    }
};

const Counter = struct {
    reads: *u32,
    ready_after: u32,
    pub fn read(c: Counter) u32 {
        c.reads.* += 1;
        return if (c.reads.* > c.ready_after) 0x5 else 0x1;
    }
};

test "waitEq returns ok once the masked value matches, else hw_timeout" {
    var reads: u32 = 0;
    try std.testing.expectEqual(ln.ok, ln.waitEq(Counter{ .reads = &reads, .ready_after = 3 }, 0x4, 0x4));
    try std.testing.expectEqual(@as(u32, 4), reads);
    reads = 0;
    try std.testing.expectEqual(ln.hw_timeout, ln.waitEq(Counter{ .reads = &reads, .ready_after = ln.busy_loop_max }, 0x4, 0x4));
    try std.testing.expectEqual(ln.busy_loop_max, reads);
}

test "softReset pulses SWRST then clears it" {
    var f = Fake{};
    try std.testing.expectEqual(ln.ok, ln.softReset(&f));
    try std.testing.expectEqual(@as(usize, 2), f.n);
    try std.testing.expectEqual(ln.rstcr_swrst, f.writes[0].value);
    try std.testing.expectEqual(@as(u32, 0), f.writes[1].value);
    try std.testing.expectEqual(ln.off_rstcr, f.writes[1].off);
}

test "hsClockStart sets HSCLMD only in continuous mode and waits for LP2HS" {
    var f = Fake{};
    var s = State{};
    f.regs[ln.off_plsr / 4] = ln.plsr_cllp2hs;
    try std.testing.expectEqual(ln.ok, ln.hsClockStart(&f, s.flags()));
    try std.testing.expectEqual(ln.hsclk_start, f.regs[ln.off_hsclksetr / 4]);
    s.cont = true;
    try std.testing.expectEqual(ln.ok, ln.hsClockStart(&f, s.flags()));
    try std.testing.expectEqual(ln.hsclk_start | ln.hsclk_continuous, f.regs[ln.off_hsclksetr / 4]);
    f.regs[ln.off_plsr / 4] = 0;
    try std.testing.expectEqual(ln.hw_timeout, ln.hsClockStart(&f, s.flags()));
}

test "hsClockStop clears HSCLKSETR and waits for HS2LP" {
    var f = Fake{};
    f.regs[ln.off_hsclksetr / 4] = 0x3;
    f.regs[ln.off_plsr / 4] = ln.plsr_clhs2lp;
    try std.testing.expectEqual(ln.ok, ln.hsClockStop(&f));
    try std.testing.expectEqual(@as(u32, 0), f.regs[ln.off_hsclksetr / 4]);
    f.regs[ln.off_plsr / 4] = ln.plsr_cllp2hs;
    try std.testing.expectEqual(ln.hw_timeout, ln.hsClockStop(&f));
}

test "ulpsEnter rejects none and clock lane in continuous mode" {
    var f = Fake{};
    var s = State{ .cont = true };
    try std.testing.expectEqual(ln.invalid_arg, ln.ulpsEnter(&f, s.flags(), ln.lane_none));
    try std.testing.expectEqual(@as(u8, 0), f.errs);
    try std.testing.expectEqual(ln.invalid_arg, ln.ulpsEnter(&f, s.flags(), ln.lane_clock));
    try std.testing.expectEqual(@as(u8, 1), f.errs);
    try std.testing.expectEqual(@as(usize, 0), f.n);
}

test "ulpsEnter pulses each lane once and tracks state" {
    var f = Fake{};
    var s = State{};
    try std.testing.expectEqual(ln.ok, ln.ulpsEnter(&f, s.flags(), ln.lane_clock | ln.lane_data));
    try std.testing.expectEqual(ln.ulpscr_dlent | ln.ulpscr_clent, f.regs[ln.off_ulpscr / 4]);
    try std.testing.expect(s.clk and s.dat);
    try std.testing.expectEqual(ln.ok, ln.ulpsEnter(&f, s.flags(), ln.lane_data));
    try std.testing.expectEqual(@as(u32, 0), f.regs[ln.off_ulpscr / 4]);
}

test "ulpsExit only exits lanes that are in ULPS" {
    var f = Fake{};
    var s = State{ .dat = true };
    try std.testing.expectEqual(ln.invalid_arg, ln.ulpsExit(&f, s.flags(), ln.lane_none));
    try std.testing.expectEqual(ln.ok, ln.ulpsExit(&f, s.flags(), ln.lane_clock | ln.lane_data));
    try std.testing.expectEqual(ln.ulpscr_dlexit, f.regs[ln.off_ulpscr / 4]);
    try std.testing.expect(!s.dat and !s.clk);
    s.clk = true;
    try std.testing.expectEqual(ln.ok, ln.ulpsExit(&f, s.flags(), ln.lane_clock));
    try std.testing.expectEqual(ln.ulpscr_clexit, f.regs[ln.off_ulpscr / 4]);
}
