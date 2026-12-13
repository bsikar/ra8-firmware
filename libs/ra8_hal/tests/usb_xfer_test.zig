//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const xfer = @import("usb_xfer");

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
    frdy_err: u16 = 0,
    fifo_rx: [64]u8 = @splat(0),
    pipe_pid: u16 = 0,
    dcp_pid: u16 = 0,

    pub fn pick(self: *FakeOps, speed: u8) ?*FakeReg {
        return if (speed == 0) &self.fs else null;
    }
    pub fn selectCfifo(_: *FakeOps, r: *FakeReg, pipe_num: u16, _: bool) void {
        r.write16(0x020, pipe_num);
    }
    pub fn waitFrdy(self: *FakeOps, _: *FakeReg) u16 {
        return self.frdy_err;
    }
    pub fn fifoWrite(_: *FakeOps, _: *FakeReg, _: ?[*]const u8, _: u16) void {}
    pub fn fifoRead(self: *FakeOps, _: *FakeReg, dst: [*]u8, len: u16) void {
        @memcpy(dst[0..len], self.fifo_rx[0..len]);
    }
    pub fn dcpPushChunk(self: *FakeOps, _: *FakeReg, _: ?[*]const u8, _: u16) u16 {
        return self.frdy_err;
    }
    pub fn pipePid(self: *FakeOps, _: *FakeReg, _: u8, pid: u16) void {
        self.pipe_pid = pid;
    }
    pub fn dcpPid(self: *FakeOps, _: *FakeReg, pid: u16) void {
        self.dcp_pid = pid;
    }
    pub fn err(_: *FakeOps, _: [*:0]const u8) void {}
    pub fn errVal(_: *FakeOps, _: [*:0]const u8, _: u32) void {}
};

test "queueIn, dcpInData, queueOut, rearm/park, setup, controlResponse" {
    var ops = FakeOps{};
    var probes = xfer.DcpProbes{};

    try std.testing.expectEqual(xfer.err_invalid_arg, xfer.dcpInData(&ops, 9, null, 0, &probes));
    try std.testing.expectEqual(@as(u8, 2), probes.last_err);

    const payload: [70]u8 = @splat(1);
    try std.testing.expectEqual(@as(u16, 0), xfer.dcpInData(&ops, 0, &payload, 70, &probes));
    try std.testing.expectEqual(@as(u8, 0), probes.last_err);
    try std.testing.expectEqual(@as(u16, 1), ops.dcp_pid);

    var out: [8]u8 = @splat(0);
    var len: u16 = 8;
    try std.testing.expectEqual(xfer.err_no_data, xfer.queueOut(&ops, 0, 1, &out, &len, true));
    try std.testing.expectEqual(@as(u16, 0), len);

    len = 8;
    ops.fs.write16(0x046, 1 << 1);
    ops.fs.write16(0x022, 0);
    try std.testing.expectEqual(xfer.err_no_data, xfer.queueOut(&ops, 0, 1, &out, &len, true));
    try std.testing.expectEqual(@as(u16, 0), len);
    try std.testing.expectEqual(@as(u16, 0x4000), ops.fs.read16(0x022));

    len = 8;
    ops.fs.write16(0x046, 1 << 1);
    ops.fs.write16(0x022, 4);
    ops.fifo_rx[0..4].* = .{ 10, 20, 30, 40 };
    try std.testing.expectEqual(@as(u16, 0), xfer.queueOut(&ops, 0, 1, &out, &len, false));
    try std.testing.expectEqual(@as(u16, 4), len);
    try std.testing.expectEqualSlices(u8, &.{ 10, 20, 30, 40 }, out[0..4]);

    try std.testing.expectEqual(@as(u16, 0), xfer.rearmOutPipe(&ops, 0, 1));
    try std.testing.expectEqual(@as(u16, 0), xfer.parkOutPipe(&ops, 0, 1));

    var setup: SetupPacket = undefined;
    ops.fs.write16(0x040, xfer.intsts0_mask_valid);
    ops.fs.write16(0x054, 0x0680);
    ops.fs.write16(0x056, 0x0100);
    try std.testing.expectEqual(@as(u16, 0), xfer.readSetupIfValid(&ops, 0, @ptrCast(&setup)));
    try std.testing.expectEqual(@as(u8, 0x80), setup.bm_request_type);
    try std.testing.expectEqual(@as(u8, 0x06), setup.b_request);
    try std.testing.expectEqual(@as(u16, 0), xfer.controlResponse(&ops, 0, true));
    try std.testing.expectEqual(xfer.dcpctr_ccpl, ops.fs.read16(0x060));
}
