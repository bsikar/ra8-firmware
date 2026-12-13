//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests for internal/drw.zig (RA8FW-1525).

const std = @import("std");
const drw = @import("drw");

const FakeRegs = struct {
    mem: [0x110 / 4]u32 = @splat(0),
    pub fn read32(self: *const FakeRegs, off: usize) u32 {
        return self.mem[off / 4];
    }
    pub fn write32(self: *FakeRegs, off: usize, value: u32) void {
        self.mem[off / 4] = value;
    }
};

const FakeOps = struct {
    pd_rc: u16 = drw.ok,
    mstp_rc: u16 = drw.ok,
    errs: usize = 0,
    warns: usize = 0,
    infos: usize = 0,
    pub fn lpmGraphicsPowerOn(self: *FakeOps, _: u32) u16 {
        return self.pd_rc;
    }
    pub fn mstpEnable(self: *FakeOps, _: u16) u16 {
        return self.mstp_rc;
    }
    pub fn mstpDisable(self: *FakeOps, _: u16) u16 {
        return self.mstp_rc;
    }
    pub fn logInfoVal(self: *FakeOps, _: [*:0]const u8, _: u32) void {
        self.infos += 1;
    }
    pub fn logWarn(self: *FakeOps, _: [*:0]const u8) void {
        self.warns += 1;
    }
    pub fn logError(self: *FakeOps, _: [*:0]const u8) void {
        self.errs += 1;
    }
    pub fn logErrorVal(self: *FakeOps, _: [*:0]const u8, _: u32) void {
        self.errs += 1;
    }
};

test "init, deinit, blend, texture, and clut sequence" {
    var regs = FakeRegs{};
    var ops = FakeOps{};
    var st = drw.State{};

    try std.testing.expectEqual(drw.null_ptr, st.init(&regs, &ops, null));
    try std.testing.expectEqual(@as(usize, 1), ops.errs);

    const cfg = drw.Config{
        .framebuffer_addr = 0x6000_0000,
        .pitch_px = 1024,
        .format = drw.writefmt_argb8888,
        .enable_caches = true,
        .enable_buffered_writes = true,
    };
    try std.testing.expectEqual(drw.ok, st.init(&regs, &ops, &cfg));
    try std.testing.expectEqual(@as(u32, 0), regs.read32(drw.off_origin));
    try std.testing.expectEqual(@as(u32, 1024), regs.read32(drw.off_pitch));
    try std.testing.expectEqual(drw.cachectl_all_en, regs.read32(drw.off_cachectl));
    try std.testing.expectEqual(drw.dbwer_bwe, regs.read32(drw.off_dbwer));

    const grad = drw.Gradient{ .color1_argb8888 = 0xFF11_2233, .color2_argb8888 = 0x8044_5566 };
    try std.testing.expectEqual(drw.ok, st.setGradient(&regs, &ops, &grad));
    try std.testing.expectEqual(@as(u32, 0xFF11_2233), regs.read32(drw.off_color1));

    const blend = drw.Blend{
        .use_alpha_channel = true,
        .src_factor = true,
        .dst_factor = true,
        .src_invert = false,
        .dst_invert = false,
        .src_factor_alpha = true,
        .dst_factor_alpha = true,
        .src_invert_alpha = false,
        .dst_invert_alpha = true,
        .use_color2_dst = true,
        .global_alpha = 0x80,
    };
    try std.testing.expectEqual(drw.ok, st.setBlend(&regs, &ops, &blend));
    try std.testing.expectEqual(@as(u32, 0x8011_2233), regs.read32(drw.off_color1));

    const clut = [_]u32{ 0x11, 0x22 };
    try std.testing.expectEqual(drw.invalid_arg, st.loadClut(&regs, &ops, 255, &clut, 2));
    try std.testing.expectEqual(drw.ok, st.loadClut(&regs, &ops, 0, &clut, 2));

    regs.write32(drw.off_status, drw.status_busyenum);
    try std.testing.expectEqual(drw.hw_timeout, st.waitIdle(&regs, &ops, 2));
    regs.write32(drw.off_status, 0);
    try std.testing.expectEqual(drw.ok, st.waitIdle(&regs, &ops, 2));
    try std.testing.expectEqual(drw.invalid_arg, st.waitIdle(&regs, &ops, 0));

    try std.testing.expectEqual(drw.ok, st.deinit(&regs, &ops));
    try std.testing.expectEqual(@as(u32, 0), st.origin);
}
