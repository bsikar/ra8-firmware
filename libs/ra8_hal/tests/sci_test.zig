const std = @import("std");
const sci = @import("sci");
const sd = sci.sd;

const FakeHw = struct {
    regs: [32]u32 = @splat(0),
    mstp_fail: bool = false,
    wait_fail: bool = false,

    fn slot(addr: usize) usize {
        return (addr % 0x100) / 4;
    }

    pub fn read32(self: *const FakeHw, addr: usize) u32 {
        return self.regs[slot(addr)];
    }
    pub fn write32(self: *FakeHw, addr: usize, val: u32) void {
        self.regs[slot(addr)] = val;
    }
    pub fn waitEval(self: *const FakeHw, _: usize, _: u32, cond: bool) bool {
        if (self.wait_fail) return false;
        return cond;
    }
    pub fn guardEnter(_: *FakeHw) u32 { return 0; }
    pub fn guardExit(_: *FakeHw, _: u32) void {}
    pub fn mstpEnable(self: *FakeHw, _: u8) u16 {
        return if (self.mstp_fail) 0x109 else sci.ok;
    }
    pub fn mstpDisable(_: *FakeHw, _: u8) u16 { return sci.ok; }
    pub fn brr(_: *FakeHw, _: u32, _: u32) u8 { return 0x2A; }
    pub fn ccr1(_: *FakeHw, _: *const anyopaque) u32 { return 0x1111; }
    pub fn ccr2(_: *FakeHw, _: *const anyopaque) u32 { return 0x00FF_0000; }
    pub fn ccr3(_: *FakeHw, _: *const anyopaque) u32 { return 0x2222; }
    pub fn err(_: *FakeHw, _: [*:0]const u8) void {}
    pub fn errVal(_: *FakeHw, _: [*:0]const u8, _: u32) void {}
    pub fn infoVal(_: *FakeHw, _: [*:0]const u8, _: u32) void {}
};

test "sci init sets CCR bank and polling/async states" {
    var hw = FakeHw{};
    var states: [sci.channel_count]sd.State = @splat(.{});
    var dummy: u32 = 0;

    try std.testing.expectEqual(sci.null_ptr, sci.init(&hw, &states, 0, null));
    try std.testing.expectEqual(sci.invalid_arg, sci.init(&hw, &states, 10, &dummy));

    hw.mstp_fail = true;
    try std.testing.expectEqual(sci.hw_init_failed, sci.init(&hw, &states, 0, &dummy));
    hw.mstp_fail = false;

    try std.testing.expectEqual(sci.ok, sci.init(&hw, &states, 1, &dummy));
    try std.testing.expect(states[1].initialized);
    try std.testing.expectEqual(sci.ccr0_te | sci.ccr0_re, hw.read32(sci.regAddr(1, sci.off_ccr0)));

    try std.testing.expectEqual(sci.ok, sci.setBaud(&hw, 1, 115200, 100_000_000));
    try std.testing.expectEqual(@as(u32, 0x00FF_2A00), hw.read32(sci.regAddr(1, sci.off_ccr2)));

    hw.write32(sci.regAddr(1, sci.off_csr), (@as(u32, 1) << sci.csr_tdre) | (@as(u32, 1) << sci.csr_rdrf));
    hw.write32(sci.regAddr(1, sci.off_rdr), 0xA5);
    try std.testing.expectEqual(sci.ok, sci.putcPolling(&hw, 1, 0x5A));
    try std.testing.expectEqual(@as(u32, 0x5A), hw.read32(sci.regAddr(1, sci.off_tdr)));
    var rx: u8 = 0;
    try std.testing.expectEqual(sci.ok, sci.getcPolling(&hw, 1, &rx));
    try std.testing.expectEqual(@as(u8, 0xA5), rx);

    const tx = [_]u8{ 1, 2 };
    var buf: [2]u8 = undefined;
    try std.testing.expectEqual(sci.ok, sci.writeAsync(&hw, &states, 1, &tx, 2));
    try std.testing.expectEqual(sci.busy, sci.writeAsync(&hw, &states, 1, &tx, 2));
    try std.testing.expectEqual(sci.ok, sci.readAsync(&hw, &states, 1, &buf, 2));
    try std.testing.expectEqual(sci.ok, sci.abort(&hw, &states, 1, sci.dir_both));
    try std.testing.expectEqual(@as(u32, 0), states[1].tx_len);
    try std.testing.expectEqual(@as(u32, 0), states[1].rx_len);

    try std.testing.expectEqual(sci.ok, sci.receiveSuspend(&hw, 1));
    try std.testing.expectEqual(@as(u32, 0), hw.read32(sci.regAddr(1, sci.off_ccr0)) & sci.ccr0_re);
    try std.testing.expectEqual(sci.ok, sci.receiveResume(&hw, 1));
    try std.testing.expectEqual(sci.ccr0_re, hw.read32(sci.regAddr(1, sci.off_ccr0)) & sci.ccr0_re);

    try std.testing.expectEqual(sci.ok, sci.deinit(&hw, &states, 1));
    try std.testing.expect(!states[1].initialized);
}
