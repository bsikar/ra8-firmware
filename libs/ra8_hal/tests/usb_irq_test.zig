//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const irq = @import("usb_irq");

const SetupPacket = extern struct {
    bm_request_type: u8,
    b_request: u8,
    w_value: u16,
    w_index: u16,
    w_length: u16,
};

const FakeReg = struct {
    mem: [0x120]u8 = @splat(0),
    pub fn read16(self: *FakeReg, off: usize) u16 {
        return std.mem.readInt(u16, self.mem[off..][0..2], .little);
    }
    pub fn write16(self: *FakeReg, off: usize, val: u16) void {
        std.mem.writeInt(u16, self.mem[off..][0..2], val, .little);
    }
    pub fn rmw16(self: *FakeReg, off: usize, set_mask: u16, clr_mask: u16) void {
        self.write16(off, (self.read16(off) & ~clr_mask) | set_mask);
    }
};

const FakeOps = struct {
    fs: FakeReg = .{},
    hs: FakeReg = .{},
    mstp_err: u16 = 0,

    pub fn pick(self: *FakeOps, speed: u8) ?*FakeReg {
        if (speed == 0) return &self.fs;
        if (speed == 1) return &self.hs;
        return null;
    }
    pub fn mstpEnable(self: *FakeOps, _: u16) u16 {
        return self.mstp_err;
    }
    pub fn mstpDisable(self: *FakeOps, _: u16) u16 {
        return self.mstp_err;
    }
    pub fn usbhsPhyBringup(_: *FakeOps, r: *FakeReg) u16 {
        r.write16(0x000, 0x0081);
        return 0;
    }
    pub fn infoVal(_: *FakeOps, _: [*:0]const u8, _: u32) void {}
    pub fn err(_: *FakeOps, _: [*:0]const u8) void {}
    pub fn errVal(_: *FakeOps, _: [*:0]const u8, _: u32) void {}
};

var cb_calls: u32 = 0;
var cb_mask: u16 = 0;
fn testCb(ctx: ?*anyopaque, _: u8, mask: u16) callconv(.c) void {
    _ = ctx;
    cb_calls += 1;
    cb_mask = mask;
}

test "dispatch uses race-free W0C ack and invokes per-speed handler" {
    var ops = FakeOps{};
    var table = irq.HandlerTable{};
    cb_calls = 0;
    irq.attachHandler(&table, 1, &testCb, null);
    ops.hs.write16(0x040, 0x1808);
    irq.dispatch(&ops, &table, 1);
    try std.testing.expectEqual(@as(u32, 1), cb_calls);
    try std.testing.expectEqual(@as(u16, 0x1808), cb_mask);
    try std.testing.expectEqual(@as(u16, ~@as(u16, 0x1800)), ops.hs.read16(0x040));
}

test "hostInit, hostDeinit, hostBusReset, hostSetUact, hostSetupRequest" {
    var ops = FakeOps{};
    try std.testing.expectEqual(@as(u16, 0), irq.hostInit(&ops, 1));
    try std.testing.expectEqual(irq.dvstctr_vbusen, ops.hs.read16(0x008));

    try std.testing.expectEqual(@as(u16, 0), irq.hostBusReset(&ops, 1, true));
    try std.testing.expectEqual(irq.dvstctr_vbusen | irq.dvstctr_usbrst, ops.hs.read16(0x008));

    try std.testing.expectEqual(@as(u16, 0), irq.hostSetUact(&ops, 1, true));
    try std.testing.expect((ops.hs.read16(0x008) & irq.dvstctr_uact) != 0);

    const setup = SetupPacket{ .bm_request_type = 0x80, .b_request = 0x06, .w_value = 0x0100, .w_index = 0, .w_length = 18 };
    try std.testing.expectEqual(@as(u16, 0), irq.hostSetupRequest(&ops, 1, @ptrCast(&setup)));
    try std.testing.expectEqual(@as(u16, 0x0680), ops.hs.read16(0x054));
    try std.testing.expectEqual(irq.err_busy, irq.hostSetupRequest(&ops, 1, @ptrCast(&setup)));
    try std.testing.expectEqual(irq.err_null_ptr, irq.hostSetupRequest(&ops, 1, null));
    try std.testing.expectEqual(@as(u16, 0), irq.hostDeinit(&ops, 1));
}
