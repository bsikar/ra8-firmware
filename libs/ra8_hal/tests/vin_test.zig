const std = @import("std");
const vin = @import("vin");

const FakeHw = struct {
    regs: [256]u32 = @splat(0),

    pub fn read32(self: *const FakeHw, off: usize) u32 {
        return self.regs[off / 4];
    }
    pub fn write32(self: *FakeHw, off: usize, val: u32) void {
        self.regs[off / 4] = val;
    }
    pub fn waitEval(_: *const FakeHw, _: usize, _: u32, cond: bool) bool {
        return cond;
    }
    pub fn mstpEnable(_: *FakeHw, _: u16) u16 {
        return vin.ok;
    }
    pub fn mstpDisable(_: *FakeHw, _: u16) u16 {
        return vin.ok;
    }
    pub fn err(_: *FakeHw, _: [*:0]const u8) void {}
    pub fn errVal(_: *FakeHw, _: [*:0]const u8, _: u32) void {}
    pub fn info(_: *FakeHw, _: [*:0]const u8) void {}
    pub fn infoVal(_: *FakeHw, _: [*:0]const u8, _: u32) void {}
};

test "vin Config/ModuleStatus layouts, init, arm/disarm, window, csc/uds" {
    try std.testing.expectEqual(@as(usize, 28), @sizeOf(vin.Config));
    try std.testing.expectEqual(@as(usize, 6), @sizeOf(vin.ModuleStatus));

    var hw = FakeHw{};
    var st = vin.State{};
    const cfg = vin.Config{
        .input_fmt = 1,
        .bypass_csc = true,
        .big_endian = false,
        .interlace_mode = 0,
        .pixel_clip_mode = 3,
        .image_stride_px = 640,
        .framebuffer_addr_1 = 0x2000_0000,
        .framebuffer_addr_2 = 0,
        .framebuffer_addr_3 = 0,
        .interrupt_enable = vin.int_fme,
        .scanline_compare = 0,
    };

    try std.testing.expectEqual(vin.null_ptr, vin.init(&hw, null));
    try std.testing.expectEqual(vin.ok, vin.init(&hw, &cfg));
    try std.testing.expectEqual(@as(u32, 640), hw.read32(vin.off_is));

    try std.testing.expectEqual(vin.ok, vin.setWindow(&hw, 10, 20, 100, 50));
    try std.testing.expectEqual(@as(u32, 109), hw.read32(vin.off_epprc));

    var frame: [256]u8 align(128) = @splat(0);
    try std.testing.expectEqual(vin.ok, vin.captureStart(&hw, &st, &frame, 16, 16, 4));
    try std.testing.expectEqual(@as(u32, 256), st.frame_len);
    try std.testing.expectEqual(vin.ok, vin.captureDisarm(&hw));
    try std.testing.expectEqual(vin.invalid_state, vin.captureDisarm(&hw));
    var y: [256]u8 = undefined;
    var cb: [256]u8 = undefined;
    var cr: [256]u8 = undefined;
    for (0..256) |i| {
        y[i] = @intCast(i);
        cb[i] = @intCast(i ^ 0xA5);
        cr[i] = @intCast(i ^ 0x5A);
    }
    try std.testing.expectEqual(vin.ok, vin.lutProgram(&hw, &y, &cb, &cr, true));
    try std.testing.expectEqual((@as(u32, 255) << 20) | (@as(u32, 255) << 10) | 255, hw.read32(vin.off_lutp));
    try std.testing.expectEqual((@as(u32, 0xFF) << 16) | (@as(u32, 0x5A) << 8) | 0xA5, hw.read32(vin.off_lutd));
    try std.testing.expect((hw.read32(vin.off_mc) & vin.mc_lute) != 0);

    try std.testing.expectEqual(vin.ok, vin.deinit(&hw, &st));
}
