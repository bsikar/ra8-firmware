const std = @import("std");
const ssie = @import("ssie");

const FakeHw = struct {
    regs: [2][16]u32 = .{ @splat(0), @splat(0) },

    fn ch(addr: usize) usize {
        return (addr - ssie.ssie0_base) / ssie.channel_stride;
    }
    fn slot(addr: usize) usize {
        return ((addr - ssie.ssie0_base) % ssie.channel_stride) / 4;
    }

    pub fn read32(self: *const FakeHw, addr: usize) u32 {
        return self.regs[ch(addr)][slot(addr)];
    }
    pub fn write32(self: *FakeHw, addr: usize, val: u32) void {
        self.regs[ch(addr)][slot(addr)] = val;
    }
    pub fn waitEval(_: *const FakeHw, _: usize, _: u32, cond: bool) bool { return cond; }
    pub fn mstpEnable(_: *FakeHw, _: u16) u16 { return ssie.ok; }
    pub fn mstpDisable(_: *FakeHw, _: u16) u16 { return ssie.ok; }
    pub fn detachDma(_: *FakeHw, _: u8) u16 { return ssie.ok; }
    pub fn err(_: *FakeHw, _: [*:0]const u8) void {}
    pub fn errVal(_: *FakeHw, _: [*:0]const u8, _: u32) void {}
    pub fn infoVal(_: *FakeHw, _: [*:0]const u8, _: u32) void {}
};

test "ssie Cfg/Status layout, init, start/stop, buffer I/O, dispatch" {
    try std.testing.expectEqual(@as(usize, 16), @sizeOf(ssie.Cfg));
    try std.testing.expectEqual(@as(usize, 16), @sizeOf(ssie.Status));

    var hw = FakeHw{};
    var rt = [2]ssie.Runtime{ .{}, .{} };
    const cfg = ssie.Cfg{
        .role = 1,
        .format = 0,
        .data_word = 1,
        .system_word = 3,
        .bclk_div = 2,
        .use_gpt_clk = false,
        .long_frame = true,
        .bckp_rising = false,
        .lrckp_low = false,
        .spdp_high = false,
        .byte_swap = false,
        .lr_continue = true,
        .bck_idle_stop = false,
        .enable_aucke = true,
        .tx_threshold = 4,
        .rx_threshold = 2,
    };

    try std.testing.expectEqual(ssie.null_ptr, ssie.init(&hw, &rt, 0, null));
    try std.testing.expectEqual(ssie.ok, ssie.init(&hw, &rt, 0, &cfg));
    try std.testing.expect(rt[0].initialized);

    hw.write32(ssie.regAddr(0, ssie.off_ssisr), ssie.mask_iirq);
    try std.testing.expectEqual(ssie.ok, ssie.start(&hw, 0, 2));
    try std.testing.expectEqual(ssie.mask_ten, hw.read32(ssie.regAddr(0, ssie.off_ssicr)) & ssie.mask_ren_ten);
    try std.testing.expectEqual(ssie.ok, ssie.stop(&hw, 0));

    const samples = [_]u32{ 0x1234, 0x5678 };
    var written: u16 = 0;
    try std.testing.expectEqual(ssie.ok, ssie.writeBuffer(&hw, 0, &samples, 2, &written));
    try std.testing.expectEqual(@as(u16, 2), written);

    hw.write32(ssie.regAddr(0, ssie.off_ssifsr), 1 << 8);
    hw.write32(ssie.regAddr(0, ssie.off_ssifrdr), 0xDEAD_BEEF);
    var out_buf: [2]u32 = @splat(0);
    var read_cnt: u16 = 0;
    try std.testing.expectEqual(ssie.ok, ssie.readBuffer(&hw, 0, &out_buf, 1, &read_cnt));
    try std.testing.expectEqual(@as(u16, 1), read_cnt);
    try std.testing.expectEqual(@as(u32, 0xDEAD_BEEF), out_buf[0]);

    var st: ssie.Status = undefined;
    try std.testing.expectEqual(ssie.ok, ssie.getStatus(&hw, 0, &st));
    try std.testing.expect(st.idle);

    try std.testing.expectEqual(ssie.ok, ssie.deinit(&hw, &rt, 0));
    try std.testing.expect(!rt[0].initialized);
}
