const std = @import("std");
const ceu = @import("ceu");

const FakeHw = struct {
    plane_a: [64]u32 = @splat(0),
    plane_b: [64]u32 = @splat(0),

    fn sliceFor(self: anytype, off: usize) *u32 {
        if (off >= ceu.plane_b_off) return &self.plane_b[(off - ceu.plane_b_off) / 4];
        return &self.plane_a[off / 4];
    }

    pub fn read32(self: *const FakeHw, off: usize) u32 {
        if (off >= ceu.plane_b_off) return self.plane_b[(off - ceu.plane_b_off) / 4];
        return self.plane_a[off / 4];
    }
    pub fn write32(self: *FakeHw, off: usize, val: u32) void {
        self.sliceFor(off).* = val;
    }
    pub fn waitEval(_: *const FakeHw, _: usize, _: u32, cond: bool) bool { return cond; }
    pub fn mstpEnable(_: *FakeHw, _: u16) u16 { return ceu.ok; }
    pub fn mstpDisable(_: *FakeHw, _: u16) u16 { return ceu.ok; }
    pub fn dmacStart(_: *FakeHw, _: u8, _: anytype) u16 { return ceu.ok; }
    pub fn minStrideBytes(_: *FakeHw, _: *const ceu.Config) u32 { return 640; }
    pub fn programFormat(_: *FakeHw, _: *const ceu.Config) void {}
    pub fn programGeometry(_: *FakeHw, _: *const ceu.Config) void {}
    pub fn programDestination(_: *FakeHw, _: *const ceu.Config) void {}
    pub fn err(_: *FakeHw, _: [*:0]const u8) void {}
    pub fn errVal(_: *FakeHw, _: [*:0]const u8, _: u32) void {}
    pub fn infoVal(_: *FakeHw, _: [*:0]const u8, _: u32) void {}
};

test "ceu init, status snapshot, capture arm, plane b mirror, dma buffer" {
    var hw = FakeHw{};
    var st = ceu.State{};
    var cfg = std.mem.zeroes(ceu.Config);
    cfg.width_px = 320;
    cfg.height_px = 240;
    cfg.interrupts = 0x201;

    try std.testing.expectEqual(ceu.null_ptr, ceu.init(&hw, &st, null));
    try std.testing.expectEqual(ceu.ok, ceu.init(&hw, &st, &cfg));
    try std.testing.expectEqual(@as(u32, 0x201), hw.read32(ceu.off_ceier));

    var align_buf: [64]u8 align(16) = @splat(0);
    try std.testing.expectEqual(ceu.ok, ceu.captureArm(&hw, &st, &align_buf));
    try std.testing.expectEqual(ceu.capsr_ce, hw.read32(ceu.off_capsr));

    hw.write32(ceu.off_cstsr, ceu.cstsr_cpton | ceu.cstsr_crst);
    var snap: ceu.Status = undefined;
    try std.testing.expectEqual(ceu.ok, ceu.statusSnapshot(&hw, &snap));
    try std.testing.expect(snap.capturing);
    try std.testing.expectEqual(@as(u8, 1), snap.active_plane);

    hw.write32(ceu.off_camor, 0x1234_5678);
    try std.testing.expectEqual(ceu.ok, ceu.planeBProgram(&hw, null));
    try std.testing.expectEqual(@as(u32, 0x1234_5678), hw.read32(ceu.plane_b_off + ceu.off_camor));
    try std.testing.expectEqual(ceu.ok, ceu.deinit(&hw, &st));
}
