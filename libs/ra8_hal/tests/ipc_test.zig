const std = @import("std");
const ipc = @import("ipc");

const FakeHw = struct {
    regs: [4][8]u32 = .{ @splat(0), @splat(0), @splat(0), @splat(0) },
    ipcsar: u32 = 0,
    ipcpar: u32 = 0,

    pub fn read32(self: *const FakeHw, addr: usize) u32 {
        if (addr == ipc.ipcsar_addr) return self.ipcsar;
        if (addr == ipc.ipcpar_addr) return self.ipcpar;
        const rel = (addr & ~ipc.ns_alias_offset) - ipc.ipc_base - ipc.off_ipc0_ch0;
        return self.regs[rel / ipc.channel_stride][(rel % ipc.channel_stride) / 4];
    }
    pub fn write32(self: *FakeHw, addr: usize, val: u32) void {
        const rel = (addr & ~ipc.ns_alias_offset) - ipc.ipc_base - ipc.off_ipc0_ch0;
        self.regs[rel / ipc.channel_stride][(rel % ipc.channel_stride) / 4] = val;
    }
    pub fn barrier(_: *FakeHw) void {}
    pub fn err(_: *FakeHw, _: [*:0]const u8) void {}
    pub fn infoVal(_: *FakeHw, _: [*:0]const u8, _: u32) void {}
};

test "ipc Config layout, channel routing, NS alias, messaging, attribution" {
    try std.testing.expectEqual(@as(usize, 8), @sizeOf(ipc.Config));
    try std.testing.expectEqual(@as(usize, 2), @sizeOf(ipc.Attr));
    try std.testing.expectEqual(ipc.ipc_base + ipc.ns_alias_offset + ipc.off_ipc0_ch0, ipc.channelAddr(0, true, 0));

    var hw = FakeHw{};
    var st = ipc.DispatcherState{};
    const cfg = ipc.Config{ .channel = 0, .reset_fifo = true, .clear_status = true, .event_mask = ipc.evt_msg_ready };
    try std.testing.expectEqual(ipc.ok, ipc.init(&hw, &st, &cfg, false));
    try std.testing.expect(st.channels[0].active);

    var ch: u8 = 0;
    try std.testing.expectEqual(ipc.ok, ipc.channelForSend(&hw, 0, 1, &ch));
    try std.testing.expectEqual(@as(u8, 3), ch);
    try std.testing.expectEqual(ipc.ok, ipc.channelForRecv(&hw, 1, 1, &ch));
    try std.testing.expectEqual(@as(u8, 3), ch);

    try std.testing.expectEqual(ipc.ok, ipc.sendMessage(&hw, 0, 0xCAFE, false));
    try std.testing.expectEqual(@as(u32, 0xCAFE), hw.read32(ipc.channelAddr(0, false, ipc.off_txd)));
    hw.write32(ipc.channelAddr(0, false, ipc.off_sta), ipc.sta_rdy);
    hw.write32(ipc.channelAddr(0, false, ipc.off_rxd), 0x1234);
    var msg: u32 = 0;
    try std.testing.expectEqual(ipc.ok, ipc.recvMessage(&hw, 0, &msg, false));
    try std.testing.expectEqual(@as(u32, 0x1234), msg);

    hw.ipcsar = @as(u32, 1) << 16;
    var ok_acc = false;
    const req = ipc.Attr{ .world = 1, .access = 0 };
    try std.testing.expectEqual(ipc.ok, ipc.canAccess(&hw, 0, &req, &ok_acc));
    try std.testing.expect(ok_acc);

    try std.testing.expectEqual(ipc.ok, ipc.deinit(&hw, &st, 0, false));
    try std.testing.expect(!st.channels[0].active);
}
