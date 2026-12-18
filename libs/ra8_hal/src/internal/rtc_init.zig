//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RTC init, count-source start and clock init (RA8FW-855; ra8_rtc.c
//! is gone). Exports live in src/rtc_init_abi.zig. `hw` supplies
//! wait(reg, mask, expect), delay(ms), prcr(value), running(reg, mask),
//! info(msg), infoVal(msg, value) and err(msg). HUM Ch 26 and Ch 9.

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const hw_init_failed: u16 = 0x201;

/// `ra8_rtc_clk_src_t`: RCKSEL 0 = sub-clock, 1 = LOCO.
const clk_subclock: u8 = 0;
const clk_loco: u8 = 1;

/// RCR2 bits (HUM Ch 26.2.21 p 1232).
pub const rcr2_start: u8 = 0x01;
const rcr2_reset: u8 = 0x02;
pub const rcr2_hr24: u8 = 0x40;
pub const rcr2_cntmd: u8 = 0x80;

/// PRCR: 0xA5 key | PRC0 (CGC), then the key alone to relock.
pub const prcr_unlock_cgc: u16 = 0xA501;
pub const prcr_lock_all: u16 = 0xA500;
/// LCSTP / SOSTP, bit 0 of LOCOCR / SOSCCR.
pub const osc_stop: u8 = 0x01;
pub const somcr_drv_standard: u8 = 0;

pub const stab_sub_ms: u32 = 1000;
pub const stab_loco_ms: u32 = 5;
pub const six_clocks_ms: u32 = 1;
pub const reset_ms: u32 = 5;
/// RFRL for a 32.768 kHz LOCO: (32768 / 128) - 1.
pub const rfrl_32768: u16 = 0x00FF;

pub const View = struct {
    rcr1: *volatile u8,
    rcr2: *volatile u8,
    rcr4: *volatile u8,
    rfrh: *volatile u16,
    rfrl: *volatile u16,
    lococr: *volatile u8,
    sosccr: *volatile u8,
    somcr: *volatile u8,
};

/// 24-hour calendar mode, IRQs masked, counter running.
pub fn init(hw: anytype, v: View) u16 {
    v.rcr2.* = 0;
    hw.wait(v.rcr2, rcr2_cntmd, 0);
    v.rcr1.* = 0;
    hw.wait(v.rcr1, 0xFF, 0);
    v.rcr2.* = rcr2_hr24;
    hw.wait(v.rcr2, rcr2_hr24, rcr2_hr24);
    v.rcr2.* = rcr2_hr24 | rcr2_start;
    hw.wait(v.rcr2, rcr2_start, rcr2_start);
    hw.info("rtc_init (24h calendar)");
    return ok;
}

/// Starts LOCO or the 32.768 kHz crystal and checks it is running.
pub fn startCountSource(hw: anytype, v: View, src: u8) u16 {
    hw.prcr(prcr_unlock_cgc);
    if (src == clk_loco) {
        v.lococr.* = 0;
    } else {
        v.somcr.* = somcr_drv_standard;
        v.sosccr.* = 0;
    }
    hw.prcr(prcr_lock_all);
    const reg = if (src == clk_loco) v.lococr else v.sosccr;
    hw.delay(if (src == clk_loco) stab_loco_ms else stab_sub_ms);
    return if (hw.running(reg, osc_stop)) ok else hw_init_failed;
}

/// Selects the count source, then soft-resets the prescaler against it.
pub fn clockInit(hw: anytype, v: View, src: u8) u16 {
    if (src > clk_loco) return invalid_arg;
    const osc = startCountSource(hw, v, src);
    if (osc != ok) {
        hw.err("rtc count source not running");
        return osc;
    }
    v.rcr4.* = src;
    hw.delay(six_clocks_ms);
    v.rcr2.* = v.rcr2.* & ~rcr2_start;
    hw.wait(v.rcr2, rcr2_start, 0);
    if (src == clk_loco) {
        v.rfrh.* = 0;
        v.rfrl.* = rfrl_32768;
    }
    v.rcr2.* = rcr2_reset;
    hw.delay(reset_ms);
    hw.wait(v.rcr2, rcr2_reset, 0);
    hw.infoVal("rtc clock init src", src);
    return ok;
}

// --- tests ---

const std = @import("std");
const r = @This();

/// Fake registers plus an event log of each hw call.
const Box = struct {
    rcr1: u8 = 0xFF,
    rcr2: u8 = 0,
    rcr4: u8 = 0xFF,
    rfrh: u16 = 0xFFFF,
    rfrl: u16 = 0xFFFF,
    lococr: u8 = 1,
    sosccr: u8 = 1,
    somcr: u8 = 0xFF,
    osc_ok: bool = true,
    gpa: std.mem.Allocator,
    log: std.ArrayList(u8) = .empty,

    fn view(self: *Box) r.View {
        return .{ .rcr1 = &self.rcr1, .rcr2 = &self.rcr2, .rcr4 = &self.rcr4, .rfrh = &self.rfrh, .rfrl = &self.rfrl, .lococr = &self.lococr, .sosccr = &self.sosccr, .somcr = &self.somcr };
    }
};

const Hw = struct {
    box: *Box,
    fn put(self: Hw, s: []const u8) void {
        self.box.log.appendSlice(self.box.gpa, s) catch unreachable;
    }
    fn putf(self: Hw, comptime f: []const u8, args: anytype) void {
        var buf: [32]u8 = undefined;
        self.put(std.fmt.bufPrint(&buf, f, args) catch unreachable);
    }
    pub fn wait(self: Hw, _: *volatile u8, mask: u8, expect: u8) void {
        self.putf("w{x}/{x} ", .{ mask, expect });
    }
    pub fn delay(self: Hw, ms: u32) void {
        self.putf("d{d} ", .{ms});
    }
    pub fn prcr(self: Hw, value: u16) void {
        self.put(if (value == r.prcr_unlock_cgc) "unlock " else "lock ");
    }
    pub fn running(self: Hw, _: *volatile u8, _: u8) bool {
        return self.box.osc_ok;
    }
    pub fn info(self: Hw, _: [*:0]const u8) void {
        self.put("info");
    }
    pub fn infoVal(self: Hw, _: [*:0]const u8, value: u32) void {
        self.putf("info{d}", .{value});
    }
    pub fn err(self: Hw, _: [*:0]const u8) void {
        self.put("err");
    }
};

test "init leaves 24h mode running with IRQs masked" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var box = Box{ .gpa = arena.allocator() };
    try std.testing.expectEqual(r.ok, r.init(Hw{ .box = &box }, box.view()));
    try std.testing.expectEqual(@as(u8, 0), box.rcr1);
    try std.testing.expectEqual(@as(u8, 0x41), box.rcr2);
    try std.testing.expectEqualStrings("w80/0 wff/0 w40/40 w1/1 info", box.log.items);
}

test "clockInit LOCO programs RFR and soft-resets in order" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var box = Box{ .rcr2 = 0x41, .gpa = arena.allocator() };
    try std.testing.expectEqual(r.ok, r.clockInit(Hw{ .box = &box }, box.view(), r.clk_loco));
    try std.testing.expectEqual(@as(u8, 0), box.lococr);
    try std.testing.expectEqual(@as(u8, 1), box.rcr4);
    try std.testing.expectEqual(@as(u16, 0), box.rfrh);
    try std.testing.expectEqual(@as(u16, 0xFF), box.rfrl);
    try std.testing.expectEqual(r.rcr2_reset, box.rcr2);
    try std.testing.expectEqualStrings("unlock lock d5 d1 w1/0 d5 w2/0 info1", box.log.items);
}

test "clockInit sub-clock leaves RFR alone and waits for the crystal" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var box = Box{ .gpa = arena.allocator() };
    try std.testing.expectEqual(r.ok, r.clockInit(Hw{ .box = &box }, box.view(), r.clk_subclock));
    try std.testing.expectEqual(@as(u8, 0), box.sosccr | box.somcr | box.rcr4);
    try std.testing.expectEqual(@as(u16, 0xFFFF), box.rfrl);
    try std.testing.expectEqualStrings("unlock lock d1000 d1 w1/0 d5 w2/0 info0", box.log.items);
}

test "clockInit rejects a bad source and reports a dead oscillator" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var box = Box{ .osc_ok = false, .gpa = arena.allocator() };
    try std.testing.expectEqual(r.invalid_arg, r.clockInit(Hw{ .box = &box }, box.view(), 2));
    try std.testing.expectEqual(r.hw_init_failed, r.clockInit(Hw{ .box = &box }, box.view(), r.clk_loco));
    try std.testing.expectEqual(@as(u8, 0xFF), box.rcr4);
    try std.testing.expectEqualStrings("unlock lock d5 err", box.log.items);
}
