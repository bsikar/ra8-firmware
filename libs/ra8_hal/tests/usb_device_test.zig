//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const dev = @import("usb_device");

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
    lpsts: u16 = 0x4000,
    mstp_err: u16 = 0,
    last_pid: u16 = 0,
    dcp_pid: u16 = 0,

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
    pub fn usbfsModuleBringup(_: *FakeOps, r: *FakeReg) u16 {
        r.write16(0x000, 0x0401);
        return 0;
    }
    pub fn usbInitCommon(_: *FakeOps, r: *FakeReg) void {
        r.write16(0x030, dev.int0_full_mask);
    }
    pub fn readHsLpsts(self: *FakeOps) u16 {
        return self.lpsts;
    }
    pub fn selectCfifo(_: *FakeOps, r: *FakeReg, pipe_num: u16, _: bool) void {
        r.write16(0x020, pipe_num);
    }
    pub fn pipeQuiesce(_: *FakeOps, _: *FakeReg, _: u8) void {}
    pub fn pipecfgWord(_: *FakeOps, ep_addr: u8, dir: u8, ep_type: u8, _: bool) u16 {
        return @as(u16, ep_addr) | (@as(u16, dir) << 4) | (@as(u16, ep_type) << 14);
    }
    pub fn pipebufWord(_: *FakeOps, pipe_num: u8, _: u16) u16 {
        return 0x0400 | @as(u16, pipe_num);
    }
    pub fn pipePid(self: *FakeOps, _: *FakeReg, _: u8, pid: u16) void {
        self.last_pid = pid;
    }
    pub fn dcpPid(self: *FakeOps, _: *FakeReg, pid: u16) void {
        self.dcp_pid = pid;
    }
    pub fn infoVal(_: *FakeOps, _: [*:0]const u8, _: u32) void {}
    pub fn err(_: *FakeOps, _: [*:0]const u8) void {}
    pub fn errVal(_: *FakeOps, _: [*:0]const u8, _: u32) void {}
};

test "init, deinit, attach, status, state decode, busreset" {
    var ops = FakeOps{};
    var probes = dev.Probes{};
    try std.testing.expectEqual(dev.err_invalid_arg, dev.init(&ops, 9, &probes));
    try std.testing.expectEqual(@as(u16, 0), dev.init(&ops, 1, &probes));
    try std.testing.expectEqual(@as(u16, 0x0081), probes.syscfg_after_phy_bringup);
    try std.testing.expectEqual(@as(u16, 0), dev.attach(&ops, 1, true, &probes));
    try std.testing.expectEqual(@as(u16, dev.syscfg_cnen | 0x0081), probes.syscfg_before_dprpu);
    try std.testing.expectEqual(@as(u16, 0), dev.attach(&ops, 1, false, &probes));
    try std.testing.expectEqual(@as(u16, 0), dev.deinit(&ops, 0));

    var st: u8 = 0;
    ops.fs.write16(0x040, dev.dvsq_suspend | dev.dvsq_address);
    try std.testing.expectEqual(@as(u16, 0), dev.getDeviceState(&ops, 0, &st));
    try std.testing.expectEqual(dev.dev_state_suspended, st);
    try std.testing.expectEqual(dev.err_null_ptr, dev.getDeviceState(&ops, 0, null));

    ops.fs.write16(0x070, 0xFFFF);
    ops.fs.write16(0x046, 0xFFFF);
    try std.testing.expectEqual(@as(u16, 0), dev.busresetRearm(&ops, 0));
    try std.testing.expectEqual(@as(u16, 0), ops.fs.read16(0x070));
    try std.testing.expectEqual(dev.int0_full_mask, ops.fs.read16(0x030));
}

test "configureEndpoint and stallEndpoint validate arguments" {
    var ops = FakeOps{};
    try std.testing.expectEqual(dev.err_invalid_arg, dev.configureEndpoint(&ops, 0, 0, 1, 0, 0, 64));
    try std.testing.expectEqual(dev.err_invalid_arg, dev.configureEndpoint(&ops, 0, 1, 0, 0, 0, 64));
    try std.testing.expectEqual(dev.err_invalid_arg, dev.configureEndpoint(&ops, 0, 1, 1, 2, 0, 64));
    try std.testing.expectEqual(dev.err_invalid_arg, dev.configureEndpoint(&ops, 0, 1, 1, 0, 3, 64));
    try std.testing.expectEqual(dev.err_invalid_arg, dev.configureEndpoint(&ops, 0, 1, 1, 0, 0, 0));
    try std.testing.expectEqual(@as(u16, 0), dev.configureEndpoint(&ops, 0, 1, 2, 0, 0, 64));
    try std.testing.expectEqual(@as(u16, 1 << 1), ops.fs.read16(0x036));
    try std.testing.expectEqual(@as(u16, 1), ops.last_pid);

    try std.testing.expectEqual(@as(u16, 0), dev.stallEndpoint(&ops, 0, 0));
    try std.testing.expectEqual(@as(u16, 2), ops.dcp_pid);
    try std.testing.expectEqual(dev.err_invalid_arg, dev.stallEndpoint(&ops, 0, 10));
}
