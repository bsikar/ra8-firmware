const std = @import("std");
const i2c = @import("i3c_i2c");

const FakeHw = struct {
    regs: [160]u32 = @splat(0),
    rx_fifo: [8]u32 = @splat(0),
    rx_head: usize = 0,
    mstp_fail: bool = false,
    poll_fail: bool = false,
    inject_nack: bool = false,

    fn slot(addr: usize) usize {
        return (addr - i2c.base_addr) / 4;
    }

    pub fn read32(self: *FakeHw, addr: usize) u32 {
        const off = addr - i2c.base_addr;
        if (off == i2c.off_ntdtbp0) {
            const v = self.rx_fifo[self.rx_head];
            if (self.rx_head + 1 < self.rx_fifo.len) self.rx_head += 1;
            return v;
        }
        return self.regs[slot(addr)];
    }
    pub fn write32(self: *FakeHw, addr: usize, val: u32) void {
        self.regs[slot(addr)] = val;
    }
    pub fn poll(self: *FakeHw, _: usize, _: u32, flag_set: bool) bool {
        if (self.poll_fail) return false;
        if (self.inject_nack) self.regs[(i2c.off_bst) / 4] |= i2c.msk_bst_nackdf;
        return flag_set;
    }
    pub fn mstpEnable(self: *FakeHw, _: u16) u16 {
        return if (self.mstp_fail) i2c.busy else i2c.ok;
    }
    pub fn mstpDisable(_: *FakeHw, _: u16) u16 { return i2c.ok; }
    pub fn err(_: *FakeHw, _: [*:0]const u8) void {}
    pub fn errVal(_: *FakeHw, _: [*:0]const u8, _: u32) void {}
    pub fn infoVal(_: *FakeHw, _: [*:0]const u8, _: u32) void {}
};

test "i3c_i2c helpers, init, write/read/transfer" {
    try std.testing.expect(!i2c.lenBufInvalid(0, null));
    try std.testing.expect(i2c.lenBufInvalid(4, null));
    var b: u8 = 0;
    try std.testing.expect(!i2c.lenBufInvalid(4, &b));
    try std.testing.expect(!i2c.shouldDispatch(0, &b));
    try std.testing.expect(i2c.shouldDispatch(1, &b));
    try std.testing.expectEqual(@as(u8, 49), i2c.halfPeriod(100_000, 10_000_000));

    var hw = FakeHw{};
    var states: [i2c.channel_count]i2c.State = @splat(.{});
    const cfg = i2c.Cfg{ .bus_hz = 400_000, .pclka_hz = 100_000_000 };

    try std.testing.expectEqual(i2c.null_ptr, i2c.init(&hw, &states, 0, null));
    try std.testing.expectEqual(i2c.ok, i2c.init(&hw, &states, 0, &cfg));
    try std.testing.expect(states[0].initialized);

    hw.write32(i2c.base_addr + i2c.off_bcst, i2c.msk_bcst_bfref);
    hw.write32(i2c.base_addr + i2c.off_ntst, i2c.msk_ntst_tdbef0 | i2c.msk_ntst_rdbff0);
    hw.rx_fifo[0] = 0xFF;
    hw.rx_fifo[1] = 0xAB;
    hw.rx_fifo[2] = 0xCD;

    const tx = [_]u8{ 0x10 };
    var rx = [_]u8{ 0, 0 };
    try std.testing.expectEqual(i2c.ok, i2c.transfer(&hw, &states, 0, 0x50, &tx, 1, &rx, 2));
    try std.testing.expectEqualSlices(u8, &.{ 0xAB, 0xCD }, &rx);
    try std.testing.expect(!states[0].bus_held);

    hw.inject_nack = true;
    try std.testing.expectEqual(i2c.nack, i2c.write(&hw, &states, 0, 0x50, &tx, 1, false));
    hw.inject_nack = false;
    try std.testing.expectEqual(i2c.ok, i2c.deinit(&hw, &states, 0));
    try std.testing.expect(!states[0].initialized);
}
