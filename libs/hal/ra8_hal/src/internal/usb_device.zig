//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB device controller lifecycle, status, address, bus-reset rearm, and
//! endpoint configuration.

const mmio_bus = @import("mmio_bus.zig");
const core = @import("usb_core.zig");

pub const err_invalid_arg: u16 = 0x103;
pub const err_null_ptr: u16 = 0x504;

pub const dev_state_powered: u8 = 0;
pub const dev_state_default: u8 = 1;
pub const dev_state_address: u8 = 2;
pub const dev_state_configured: u8 = 3;
const dev_state_suspended: u8 = 4;

pub const syscfg_dprpu: u16 = 1 << 4;
pub const syscfg_cnen: u16 = 1 << 8;
const int0_full_mask: u16 = 0x9F00;
pub const intsts0_mask_dvsq: u16 = 0x0070;
pub const dvsq_default: u16 = 0x0010;
const dvsq_address: u16 = 0x0020;
pub const dvsq_configured: u16 = 0x0030;
pub const dvsq_suspend: u16 = 0x0040;
pub const usbaddr_mask: u16 = 0x007F;
pub const pipectr_sqclr: u16 = 0x0100;
pub const pipectr_aclrm: u16 = 0x0200;

pub const Probes = struct {
    syscfg_after_phy_bringup: u16 = 0,
    lpsts_after_phy_bringup: u16 = 0,
    syscfg_after_attach: u16 = 0,
    lpsts_after_attach: u16 = 0,
    syssts0_after_attach: u16 = 0,
    syscfg_before_dprpu: u16 = 0,
};

pub fn decodeDvsq(intsts0: u16) u8 {
    const dvsq = intsts0 & intsts0_mask_dvsq;
    if ((dvsq & dvsq_suspend) != 0) return dev_state_suspended;
    if (dvsq == dvsq_default) return dev_state_default;
    if (dvsq == dvsq_address) return dev_state_address;
    if (dvsq == dvsq_configured) return dev_state_configured;
    return dev_state_powered;
}

pub fn init(ops: anytype, speed: u8, probes: *volatile Probes) u16 {
    const reg = ops.pick(speed) orelse return err_invalid_arg;
    const mst_err = ops.mstpEnable(core.mstpId(speed));
    if (mst_err != core.ok) {
        ops.errVal("usb_init: mstp enable", mst_err);
        return mst_err;
    }
    if (speed == core.speed_hs) {
        const phy_err = ops.usbhsPhyBringup(reg);
        if (phy_err != core.ok) {
            ops.errVal("usb_init: HS PHY bring-up", phy_err);
            return phy_err;
        }
    } else {
        const fs_err = ops.usbfsModuleBringup(reg);
        if (fs_err != core.ok) {
            ops.errVal("usb_init: FS module bring-up", fs_err);
            return fs_err;
        }
    }
    ops.usbInitCommon(reg);
    if (speed == core.speed_hs) {
        probes.syscfg_after_phy_bringup = reg.read16(core.off_syscfg);
        probes.lpsts_after_phy_bringup = ops.readHsLpsts();
    }
    ops.infoVal("usb device init speed", speed);
    return core.ok;
}

pub fn deinit(ops: anytype, speed: u8) u16 {
    const reg = ops.pick(speed) orelse return err_invalid_arg;
    reg.write16(core.off_intenb0, 0);
    reg.write16(core.off_intenb1, 0);
    reg.write16(core.off_brdyenb, 0);
    reg.write16(core.off_nrdyenb, 0);
    reg.write16(core.off_bempenb, 0);
    reg.write16(core.off_syscfg, 0);
    return ops.mstpDisable(core.mstpId(speed));
}

pub fn attach(ops: anytype, speed: u8, attached: bool, probes: *volatile Probes) u16 {
    const reg = ops.pick(speed) orelse return err_invalid_arg;
    if (attached) {
        if (speed == core.speed_hs) {
            reg.rmw16(core.off_syscfg, syscfg_cnen, 0);
            probes.syscfg_before_dprpu = reg.read16(core.off_syscfg);
        }
        reg.rmw16(core.off_syscfg, syscfg_dprpu, 0);
    } else {
        reg.rmw16(core.off_syscfg, 0, syscfg_dprpu);
        if (speed == core.speed_hs) {
            reg.rmw16(core.off_syscfg, 0, syscfg_cnen);
        }
    }
    if (speed == core.speed_hs) {
        probes.syscfg_after_attach = reg.read16(core.off_syscfg);
        probes.lpsts_after_attach = ops.readHsLpsts();
        probes.syssts0_after_attach = reg.read16(core.off_syssts0);
    }
    return core.ok;
}

pub fn getStatus(ops: anytype, speed: u8, out_mask: ?*u16) u16 {
    const out = out_mask orelse {
        ops.err("out_mask must not be nullptr");
        return err_null_ptr;
    };
    const reg = ops.pick(speed) orelse return err_invalid_arg;
    out.* = reg.read16(core.off_intsts0);
    return core.ok;
}

/// Race-free W0C clear of INTSTS0 bits: write 0 only to the requested bits
/// and 1 to all others so concurrent status flags are not wiped
/// (HUM Ch 36.2.16 p 1987 Note 1, R01UH1065EJ).
pub fn clearStatus(ops: anytype, speed: u8, mask: u16) u16 {
    const reg = ops.pick(speed) orelse return err_invalid_arg;
    reg.write16(core.off_intsts0, ~mask);
    return core.ok;
}

pub fn getDeviceState(ops: anytype, speed: u8, out_state: ?*u8) u16 {
    const out = out_state orelse {
        ops.err("out_state must not be nullptr");
        return err_null_ptr;
    };
    const reg = ops.pick(speed) orelse return err_invalid_arg;
    out.* = decodeDvsq(reg.read16(core.off_intsts0));
    return core.ok;
}

pub fn setAddress(ops: anytype, speed: u8, address: u8) u16 {
    const reg = ops.pick(speed) orelse return err_invalid_arg;
    if (address > core.max_address) return err_invalid_arg;
    reg.write16(core.off_usbaddr, @as(u16, address) & usbaddr_mask);
    return core.ok;
}

pub fn busresetRearm(ops: anytype, speed: u8) u16 {
    const reg = ops.pick(speed) orelse return err_invalid_arg;
    var i: usize = 0;
    while (i < core.pipectr_count) : (i += 1) {
        reg.write16(core.off_pipectr + i * 2, 0);
    }
    reg.write16(core.off_brdysts, 0);
    reg.write16(core.off_nrdysts, 0);
    reg.write16(core.off_bempsts, 0);
    reg.write16(core.off_dcpcfg, 0);
    reg.write16(core.off_dcpmaxp, core.dcp_max_packet);
    ops.selectCfifo(reg, 0, true);
    reg.write16(core.off_cfifoctr, core.fifoctr_bclr);
    reg.write16(core.off_intenb0, int0_full_mask);
    return core.ok;
}

fn checkEpArgs(pipe_num: u8, ep_addr: u8, dir: u8, ep_type: u8, max_packet: u16) u16 {
    if (pipe_num == 0 or pipe_num > core.max_pipe_num) return err_invalid_arg;
    if (ep_addr == 0 or ep_addr > core.max_ep_addr) return err_invalid_arg;
    if (dir != core.ep_dir_in and dir != core.ep_dir_out) return err_invalid_arg;
    if (ep_type > core.ep_type_iso) return err_invalid_arg;
    if (max_packet == 0 or max_packet > core.pipe_max_packet) return err_invalid_arg;
    return core.ok;
}

pub fn configureEndpoint(
    ops: anytype,
    speed: u8,
    pipe_num: u8,
    ep_addr: u8,
    dir: u8,
    ep_type: u8,
    max_packet: u16,
) u16 {
    const reg = ops.pick(speed) orelse return err_invalid_arg;
    const arg_err = checkEpArgs(pipe_num, ep_addr, dir, ep_type, max_packet);
    if (arg_err != core.ok) return arg_err;

    ops.pipeQuiesce(reg, pipe_num);
    reg.write16(core.off_pipesel, pipe_num);
    reg.write16(core.off_pipecfg, ops.pipecfgWord(ep_addr, dir, ep_type, false));
    if (ep_type == core.ep_type_bulk) {
        reg.write16(core.off_pipebuf, ops.pipebufWord(pipe_num, max_packet));
    }
    reg.write16(core.off_pipemaxp, max_packet);
    reg.write16(core.off_pipeperi, 0);
    reg.write16(core.off_pipesel, 0);

    const ctr_off = core.off_pipectr + @as(usize, pipe_num - 1) * 2;
    const pipe_bit: u16 = @as(u16, 1) << @intCast(pipe_num);
    reg.rmw16(ctr_off, pipectr_sqclr, 0);
    reg.rmw16(ctr_off, pipectr_aclrm, 0);
    reg.rmw16(ctr_off, 0, pipectr_aclrm);
    reg.write16(core.off_brdysts, ~pipe_bit);
    reg.write16(core.off_bempsts, ~pipe_bit);
    ops.pipePid(reg, pipe_num, if (dir == core.ep_dir_out) core.pid_buf else core.pid_nak);

    if (dir == core.ep_dir_out) {
        reg.write16(core.off_brdyenb, reg.read16(core.off_brdyenb) | pipe_bit);
    } else {
        reg.write16(core.off_bempenb, reg.read16(core.off_bempenb) | pipe_bit);
    }
    return core.ok;
}

pub fn stallEndpoint(ops: anytype, speed: u8, pipe_num: u8) u16 {
    const reg = ops.pick(speed) orelse return err_invalid_arg;
    if (pipe_num > core.max_pipe_num) return err_invalid_arg;
    if (pipe_num == 0) {
        ops.dcpPid(reg, core.pid_stall);
    } else {
        ops.pipePid(reg, pipe_num, core.pid_stall);
    }
    return core.ok;
}

const std = @import("std");
const dev = @This();

const FakeReg = struct {
    bank: mmio_bus.ByteBank(0x120) = .{},
    pub fn read16(self: *FakeReg, off: usize) u16 {
        return self.bank.read16(off);
    }
    pub fn write16(self: *FakeReg, off: usize, val: u16) void {
        self.bank.write16(off, val);
    }
    pub fn rmw16(self: *FakeReg, off: usize, set_mask: u16, clr_mask: u16) void {
        self.bank.rmw16(off, clr_mask, set_mask);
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
    pub const infoVal = mmio_bus.NoopOps.infoVal;
    pub const err = mmio_bus.NoopOps.err;
    pub const errVal = mmio_bus.NoopOps.errVal;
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

test "clearStatus writes ~mask directly without W0C RMW flag wipe" {
    var ops = FakeOps{};
    // Pre-populate only DVST (bit 12); CTRT (bit 11) and VALID (bit 3) are 0.
    // A buggy RMW would write 0 to CTRT/VALID and wipe concurrent events.
    ops.fs.write16(0x040, 0x1000);
    try std.testing.expectEqual(@as(u16, 0), dev.clearStatus(&ops, 0, 0x1000));
    try std.testing.expectEqual(~@as(u16, 0x1000), ops.fs.read16(0x040));
    try std.testing.expectEqual(dev.err_invalid_arg, dev.clearStatus(&ops, 9, 0x1000));
}
