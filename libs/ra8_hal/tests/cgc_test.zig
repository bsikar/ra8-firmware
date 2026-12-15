//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const c = @import("cgc");

const Regs = struct {
    sys: [0x400]u8 = @splat(0),
    mrm: [0x10]u8 = @splat(0),
    stuck_oscsf: bool = false,
    stuck_vscr: bool = false,
    stuck_mrm_off: ?usize = null,
    stuck_scick_phase: ?u32 = null,
    scick_calls: u32 = 0,
    prcr: [8]u16 = @splat(0),
    np: usize = 0,

    pub fn readSys8(self: *Regs, off: usize) u8 {
        return self.sys[off];
    }
    pub fn writeSys8(self: *Regs, off: usize, val: u8) void {
        self.sys[off] = val;
    }
    pub fn readSys16(self: *Regs, off: usize) u16 {
        return std.mem.readInt(u16, self.sys[off..][0..2], .little);
    }
    pub fn writeSys16(self: *Regs, off: usize, val: u16) void {
        std.mem.writeInt(u16, self.sys[off..][0..2], val, .little);
        if (off == c.off_prcr and self.np < self.prcr.len) {
            self.prcr[self.np] = val;
            self.np += 1;
        }
    }
    pub fn readSys32(self: *Regs, off: usize) u32 {
        return std.mem.readInt(u32, self.sys[off..][0..4], .little);
    }
    pub fn writeSys32(self: *Regs, off: usize, val: u32) void {
        std.mem.writeInt(u32, self.sys[off..][0..4], val, .little);
    }
    pub fn evalSys8(self: *Regs, off: usize, iter: u32, cond: bool) bool {
        if (off == c.off_oscsf) return !self.stuck_oscsf and iter == 0;
        if (off == c.off_scickcr) {
            if (iter == 0) self.scick_calls += 1;
            if (self.stuck_scick_phase) |p| {
                if (self.scick_calls - 1 == p) return false;
            }
            return true;
        }
        return cond;
    }
    pub fn evalSys32(self: *Regs, off: usize, iter: u32, _: bool) bool {
        if (off == c.off_vscr) return !self.stuck_vscr and iter == 0;
        return true;
    }
    pub fn readMrm32(self: *Regs, off: usize) u32 {
        return std.mem.readInt(u32, self.mrm[off..][0..4], .little);
    }
    pub fn writeMrm32(self: *Regs, off: usize, val: u32) void {
        std.mem.writeInt(u32, self.mrm[off..][0..4], val, .little);
    }
    pub fn evalMrm32(self: *Regs, off: usize, iter: u32, _: bool) bool {
        if (self.stuck_mrm_off) |s| {
            if (s == off) return false;
        }
        return iter > 0;
    }
};

const Ops = struct {
    sram_err: u16 = 0,
    infos: usize = 0,
    errs: usize = 0,

    pub fn sramWaitState(self: *Ops, _: u32, _: u32) u16 {
        return self.sram_err;
    }
    pub fn info(self: *Ops, _: [*:0]const u8) void {
        self.infos += 1;
    }
    pub fn infoVal(self: *Ops, _: [*:0]const u8, _: u32) void {
        self.infos += 1;
    }
    pub fn errVal(self: *Ops, _: [*:0]const u8, _: u32) void {
        self.errs += 1;
    }
};

fn testOstdCb(ctx: ?*anyopaque) callconv(.c) void {
    const p: *u32 = @ptrCast(@alignCast(ctx.?));
    p.* += 1;
}

test "cgc init configures PLL1 tree, MRMS, PFB, and publishes clocks" {
    var regs = Regs{};
    var ops = Ops{};
    var state = c.State{};
    regs.writeMrm32(c.off_mrcfreq, 250);
    try std.testing.expectEqual(c.ok, c.init(&regs, &ops, &state));

    var hz: u32 = 0;
    try std.testing.expectEqual(c.ok, c.getClockHz(&state, 0, &hz));
    try std.testing.expectEqual(c.cpuclk0_hz, hz);
    try std.testing.expectEqual(c.pllccr_quickstart, regs.readSys32(c.off_pllccr));
    try std.testing.expectEqual(c.sckdivcr_quickstart, regs.readSys32(c.off_sckdivcr));
    try std.testing.expectEqual(c.cksel_pll1, regs.readSys8(c.off_sckscr));
    try std.testing.expectEqual(@as(u32, 1), regs.readMrm32(c.off_mrcpfb));
    const want_prcr = [_]u16{ 0xA501, 0xA500, 0xA501, 0xA500 };
    try std.testing.expectEqualSlices(u16, &want_prcr, regs.prcr[0..regs.np]);
}

test "cgc init timeouts propagate and re-lock PRCR" {
    var regs = Regs{ .stuck_vscr = true };
    var ops = Ops{};
    var state = c.State{};
    try std.testing.expectEqual(c.hw_timeout, c.init(&regs, &ops, &state));
    try std.testing.expectEqual(@as(u16, 0xA500), regs.prcr[regs.np - 1]);

    regs = Regs{ .stuck_mrm_off = c.off_mrefreq };
    try std.testing.expectEqual(c.hw_timeout, c.init(&regs, &ops, &state));

    regs = Regs{ .stuck_scick_phase = 1 };
    try std.testing.expectEqual(c.hw_timeout, c.init(&regs, &ops, &state));
}

test "useHoco, switchPll1Target, and stop detection guards" {
    var regs = Regs{};
    var ops = Ops{};
    var state = c.State{};
    try std.testing.expectEqual(c.ok, c.useHoco(&regs, &ops));
    try std.testing.expectEqual(c.cksel_hoco, regs.readSys8(c.off_sckscr));

    try std.testing.expectEqual(c.invalid_arg, c.switchPll1Target(&regs, &ops, &state, 0));
    try std.testing.expectEqual(c.ok, c.switchPll1Target(&regs, &ops, &state, 500_000_000));
    var hz: u32 = 0;
    try std.testing.expectEqual(c.ok, c.getClockHz(&state, 0, &hz));
    try std.testing.expectEqual(@as(u32, 500_000_000), hz);

    var count: u32 = 0;
    try std.testing.expectEqual(c.null_ptr, c.enableStopDetection(&ops, &state, null, &count));
    try std.testing.expectEqual(c.ok, c.enableStopDetection(&ops, &state, testOstdCb, &count));
    c.fakeTriggerStopDetection(&state);
    try std.testing.expectEqual(@as(u32, 1), count);
    try std.testing.expectEqual(c.ok, c.disableStopDetection(&ops, &state));
    c.fakeTriggerStopDetection(&state);
    try std.testing.expectEqual(@as(u32, 1), count);
}

test "cgc initNpuclk sets SCKDIVCR2.NPUCLK to /2 under PRCR" {
    var regs: Regs = .{};
    var ops: Ops = .{};
    regs.writeSys16(c.off_sckdivcr2, c.sckdivcr2_quickstart);
    try std.testing.expectEqual(c.ok, c.initNpuclk(&regs, &ops));
    try std.testing.expectEqual(@as(u16, 0x2120), regs.readSys16(c.off_sckdivcr2));
    try std.testing.expectEqual(@as(usize, 2), regs.np);
    try std.testing.expectEqual(@as(u16, 0xA501), regs.prcr[0]);
    try std.testing.expectEqual(@as(u16, 0xA500), regs.prcr[1]);
}
