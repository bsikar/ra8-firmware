//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const hc = @import("usb_host_ctrl");

const FakeReg = struct {
    mem: [0x100]u8 = @splat(0),
    pub fn read16(self: *FakeReg, off: usize) u16 {
        return std.mem.readInt(u16, self.mem[off..][0..2], .little);
    }
    pub fn write16(self: *FakeReg, off: usize, val: u16) void {
        std.mem.writeInt(u16, self.mem[off..][0..2], val, .little);
    }
    pub fn rmw16(self: *FakeReg, off: usize, set_mask: u16, clr_mask: u16) void {
        var next = (self.read16(off) & ~clr_mask) | set_mask;
        if (off == hc.off_dcpctr and (set_mask & hc.dcpctr_sureqclr) != 0) {
            next &= ~hc.dcpctr_sureq;
        }
        self.write16(off, next);
    }
};

const FakeOps = struct {
    hs: FakeReg = .{},
    frdy_ok: bool = true,
    sack: bool = true,
    fifo_rx: [64]u8 = @splat(0),
    dtln_on_in: ?u16 = null,
    auto_sts: bool = false,
    pushed: usize = 0,

    pub fn pick(self: *FakeOps, speed: u8) ?*FakeReg {
        return if (speed == 1) &self.hs else null;
    }
    pub fn isHs(_: *FakeOps, _: *FakeReg) bool {
        return true;
    }
    pub fn isHosted(_: *FakeOps) bool {
        return true;
    }
    pub fn evalIntsts1(self: *FakeOps, _: *FakeReg, _: u32, _: bool) bool {
        return self.sack;
    }
    pub fn dcpPid(self: *FakeOps, reg: *FakeReg, pid: u16) void {
        if (self.auto_sts and pid == hc.pid_buf) {
            reg.write16(hc.off_brdysts, hc.dcp_pipe0_bit);
            reg.write16(hc.off_bempsts, hc.dcp_pipe0_bit);
        }
    }
    pub fn selectCfifo(_: *FakeOps, _: *FakeReg, _: u16, _: bool) void {}
    pub fn waitFrdy(self: *FakeOps, reg: *FakeReg) u16 {
        if (self.frdy_ok) {
            if (self.dtln_on_in) |d| reg.write16(hc.off_cfifoctr, d);
            return hc.ok;
        }
        return hc.err_hw_timeout;
    }
    pub fn fifoRead(self: *FakeOps, _: *FakeReg, dst: [*]u8, len: u16) void {
        @memcpy(dst[0..len], self.fifo_rx[0..len]);
    }
    pub fn dcpPushChunk(self: *FakeOps, _: *FakeReg, _: ?[*]const u8, n: u16) u16 {
        self.pushed += n;
        return if (self.frdy_ok) hc.ok else hc.err_hw_timeout;
    }
    pub fn err(_: *FakeOps, _: [*:0]const u8) void {}
};

test "programDevadd, dcpOutArm, dcpOutRead" {
    var ops = FakeOps{};
    ops.hs.write16(hc.off_dvstctr0, 3);
    hc.programDevadd(&ops.hs, 2);
    try std.testing.expectEqual(@as(u16, 3 << 6), ops.hs.read16(hc.devadd0_off + 4));

    try std.testing.expectEqual(hc.ok, hc.dcpOutArm(&ops, 1));
    var buf: [16]u8 = @splat(0);
    var rx: u16 = 0;
    try std.testing.expectEqual(hc.err_no_data, hc.dcpOutRead(&ops, 1, &buf, 16, &rx));

    ops.hs.write16(hc.off_brdysts, hc.dcp_pipe0_bit);
    ops.hs.write16(hc.off_cfifoctr, 4);
    ops.fifo_rx[0..4].* = .{ 1, 2, 3, 4 };
    try std.testing.expectEqual(hc.ok, hc.dcpOutRead(&ops, 1, &buf, 16, &rx));
    try std.testing.expectEqual(@as(u16, 4), rx);
    try std.testing.expectEqualSlices(u8, &.{ 1, 2, 3, 4 }, buf[0..4]);
}

test "controlXfer covers IN, OUT, and SIGN error" {
    var ops = FakeOps{};
    var stage: u8 = 0;
    var buf: [18]u8 = @splat(0);
    var rx: u16 = 0;

    try std.testing.expectEqual(hc.err_null_ptr, hc.controlXfer(&ops, 1, null, &buf, 18, &rx, &stage));

    ops.hs.write16(hc.off_dcpmaxp, 64);
    ops.hs.write16(hc.off_brdysts, hc.dcp_pipe0_bit);
    ops.dtln_on_in = 18;
    ops.auto_sts = true;
    ops.fifo_rx[0] = 0x12;
    const get_dev = hc.SetupPacket{ .bm_request_type = 0x80, .b_request = 0x06, .w_value = 0x0100, .w_index = 0, .w_length = 18 };
    ops.hs.write16(hc.off_bempsts, hc.dcp_pipe0_bit);
    try std.testing.expectEqual(hc.ok, hc.controlXfer(&ops, 1, &get_dev, &buf, 18, &rx, &stage));
    try std.testing.expectEqual(@as(u16, 18), rx);
    try std.testing.expectEqual(@as(u8, @backingInt(hc.Stage.done)), stage);
    try std.testing.expectEqual(@as(u8, 0x12), buf[0]);

    var tx = [_]u8{ 9, 8, 7, 6 };
    const out_req = hc.SetupPacket{ .bm_request_type = 0x21, .b_request = 0x01, .w_value = 0, .w_index = 0, .w_length = 4 };
    try std.testing.expectEqual(hc.ok, hc.controlXfer(&ops, 1, &out_req, &tx, 4, null, &stage));
    try std.testing.expectEqual(@as(usize, 4), ops.pushed);

    ops.sack = false;
    ops.hs.write16(hc.off_intsts1, hc.int1_sign);
    try std.testing.expectEqual(hc.err_hw_error, hc.controlXfer(&ops, 1, &out_req, &tx, 4, null, &stage));
}
