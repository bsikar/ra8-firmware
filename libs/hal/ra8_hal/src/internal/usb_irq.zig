//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB IRQ dispatch, stop-mode helpers, and host-mode controller bring-up
//!.

const mmio_bus = @import("mmio_bus.zig");
const core = @import("usb_core.zig");

pub const err_invalid_arg: u16 = 0x103;
pub const err_busy: u16 = 0x109;
pub const err_null_ptr: u16 = 0x504;

pub const int0_ack_bits: u16 = 0xFF00;
pub const int0_default_mask: u16 = 0x9F00;
pub const fifosel_mbw_16: u16 = 0x0400;

pub const syscfg_usbe: u16 = 1 << 0;
pub const syscfg_drpd: u16 = 1 << 5;
pub const syscfg_dcfm: u16 = 1 << 6;
pub const syscfg_hse: u16 = 1 << 7;
pub const syscfg_cnen: u16 = 1 << 8;
pub const syscfg_scke: u16 = 1 << 10;

const dvstctr_uact: u16 = 1 << 4;
const dvstctr_usbrst: u16 = 1 << 6;
const dvstctr_vbusen: u16 = 1 << 9;

pub const dcpctr_sureq: u16 = 1 << 14;

pub const EventFn = *const fn (?*anyopaque, u8, u16) void;

pub const HandlerTable = struct {
    fns: [2]?EventFn = .{ null, null },
    ctxs: [2]?*anyopaque = .{ null, null },
};

fn cbSlot(speed: u8) usize {
    return if (speed == core.speed_hs) 1 else 0;
}

pub fn attachHandler(table: *HandlerTable, speed: u8, fn_ptr: ?EventFn, ctx: ?*anyopaque) void {
    const slot = cbSlot(speed);
    // Write ctx before fn_ptr so enabling a handler never exposes a stale ctx.
    table.ctxs[slot] = ctx;
    table.fns[slot] = fn_ptr;
}

pub fn dispatch(ops: anytype, table: *const HandlerTable, speed: u8) void {
    const reg = ops.pick(speed) orelse return;
    const mask = reg.read16(core.off_intsts0);
    reg.write16(core.off_intsts0, ~(mask & int0_ack_bits));
    const slot = cbSlot(speed);
    const fn_ptr = table.fns[slot] orelse return;
    fn_ptr(table.ctxs[slot], speed, mask);
}

pub fn intsts0Snapshot(ops: anytype, speed: u8) u16 {
    const reg = ops.pick(speed) orelse return 0;
    return reg.read16(core.off_intsts0);
}

pub fn enterStop(ops: anytype, speed: u8) u16 {
    if (speed != core.speed_fs and speed != core.speed_hs) return err_invalid_arg;
    return ops.mstpDisable(core.mstpId(speed));
}

pub fn exitStop(ops: anytype, speed: u8) u16 {
    if (speed != core.speed_fs and speed != core.speed_hs) return err_invalid_arg;
    return ops.mstpEnable(core.mstpId(speed));
}

fn hostInitDefaults(reg: anytype) void {
    reg.write16(core.off_cfifosel, fifosel_mbw_16);
    reg.write16(core.off_d0fifosel, fifosel_mbw_16);
    reg.write16(core.off_d1fifosel, fifosel_mbw_16);
    reg.write16(core.off_dcpcfg, 0);
    reg.write16(core.off_dcpmaxp, core.dcp_max_packet);
    reg.write16(core.off_dcpctr, 0);
    reg.write16(core.off_usbaddr, 0);
    reg.write16(core.off_intenb0, int0_default_mask);
    reg.write16(core.off_intenb1, 0);
    reg.write16(core.off_brdyenb, 0);
    reg.write16(core.off_nrdyenb, 0);
    reg.write16(core.off_bempenb, 0);
}

fn hostHsBringup(ops: anytype, reg: anytype) u16 {
    const phy_err = ops.usbhsPhyBringup(reg);
    if (phy_err != core.ok) {
        ops.errVal("host_init: HS PHY bring-up", phy_err);
        return phy_err;
    }
    reg.rmw16(core.off_syscfg, 0, syscfg_usbe);
    reg.rmw16(core.off_syscfg, syscfg_dcfm | syscfg_drpd | syscfg_cnen, 0);
    reg.rmw16(core.off_syscfg, syscfg_usbe, 0);
    return core.ok;
}

pub fn hostInit(ops: anytype, speed: u8) u16 {
    const reg = ops.pick(speed) orelse return err_invalid_arg;
    const mst_err = ops.mstpEnable(core.mstpId(speed));
    if (mst_err != core.ok) {
        ops.errVal("host_init: mstp enable", mst_err);
        return mst_err;
    }
    if (speed == core.speed_hs) {
        const hs_err = hostHsBringup(ops, reg);
        if (hs_err != core.ok) {
            ops.errVal("host_init: HS bring-up", hs_err);
            return hs_err;
        }
    } else {
        reg.write16(core.off_syscfg, syscfg_scke | syscfg_dcfm | syscfg_drpd | syscfg_usbe);
    }
    reg.write16(core.off_dvstctr0, 0);
    if (speed == core.speed_hs) {
        reg.rmw16(core.off_dvstctr0, dvstctr_vbusen, 0);
    }
    hostInitDefaults(reg);
    ops.infoVal("usb host init speed", speed);
    return core.ok;
}

pub fn hostDeinit(ops: anytype, speed: u8) u16 {
    const reg = ops.pick(speed) orelse return err_invalid_arg;
    reg.write16(core.off_dvstctr0, 0);
    reg.write16(core.off_intenb0, 0);
    reg.write16(core.off_intenb1, 0);
    reg.write16(core.off_brdyenb, 0);
    reg.write16(core.off_nrdyenb, 0);
    reg.write16(core.off_bempenb, 0);
    reg.write16(core.off_syscfg, 0);
    return ops.mstpDisable(core.mstpId(speed));
}

pub fn hostBusReset(ops: anytype, speed: u8, assert_reset: bool) u16 {
    const reg = ops.pick(speed) orelse return err_invalid_arg;
    if (assert_reset) {
        reg.rmw16(core.off_dvstctr0, dvstctr_usbrst, dvstctr_uact);
    } else {
        reg.rmw16(core.off_dvstctr0, 0, dvstctr_usbrst);
    }
    return core.ok;
}

pub fn hostSetUact(ops: anytype, speed: u8, enable: bool) u16 {
    const reg = ops.pick(speed) orelse return err_invalid_arg;
    if (enable) {
        reg.rmw16(core.off_dvstctr0, dvstctr_uact, 0);
    } else {
        reg.rmw16(core.off_dvstctr0, 0, dvstctr_uact);
    }
    return core.ok;
}

pub fn hostSetupRequest(ops: anytype, speed: u8, setup: ?*const core.SetupPacket) u16 {
    const pkt = setup orelse {
        ops.err("host_setup_request: setup");
        return err_null_ptr;
    };
    const reg = ops.pick(speed) orelse return err_invalid_arg;
    if ((reg.read16(core.off_dcpctr) & dcpctr_sureq) != 0) return err_busy;
    const req: u16 = @as(u16, pkt.bm_request_type) | (@as(u16, pkt.b_request) << 8);
    reg.write16(core.off_usbreq, req);
    reg.write16(core.off_usbval, pkt.w_value);
    reg.write16(core.off_usbindx, pkt.w_index);
    reg.write16(core.off_usbleng, pkt.w_length);
    reg.rmw16(core.off_dcpctr, dcpctr_sureq, 0);
    return core.ok;
}

const std = @import("std");
const irq = @This();

const SetupPacket = extern struct {
    bm_request_type: u8,
    b_request: u8,
    w_value: u16,
    w_index: u16,
    w_length: u16,
};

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
    pub const infoVal = mmio_bus.NoopOps.infoVal;
    pub const err = mmio_bus.NoopOps.err;
    pub const errVal = mmio_bus.NoopOps.errVal;
};

var cb_calls: u32 = 0;
var cb_mask: u16 = 0;
fn testCb(ctx: ?*anyopaque, _: u8, mask: u16) void {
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

    var tag_val: u32 = 0x1234_5678;
    const CtxCb = struct {
        var seen: u32 = 0;
        fn call(ctx: ?*anyopaque, _: u8, _: u16) void {
            const p: *u32 = @ptrCast(@alignCast(ctx orelse return));
            seen = p.*;
        }
    };
    CtxCb.seen = 0;
    irq.attachHandler(&table, 0, &CtxCb.call, &tag_val);
    ops.fs.write16(0x040, 0x0400);
    irq.dispatch(&ops, &table, 0);
    try std.testing.expectEqual(@as(u32, 0x1234_5678), CtxCb.seen);

    CtxCb.seen = 0;
    irq.attachHandler(&table, 0, null, null);
    ops.fs.write16(0x040, 0x0400);
    irq.dispatch(&ops, &table, 0);
    try std.testing.expectEqual(@as(u32, 0), CtxCb.seen);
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
