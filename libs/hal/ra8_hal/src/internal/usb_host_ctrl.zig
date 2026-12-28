//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Synchronous polled host control-transfer engine (SETUP + DATA + STATUS)
//! and non-blocking DCP OUT arm/read.

const mmio_bus = @import("mmio_bus.zig");
pub const ok: u16 = 0;
pub const err_invalid_arg: u16 = 0x103;
pub const err_busy: u16 = 0x109;
pub const err_no_data: u16 = 0x10A;
pub const err_hw_timeout: u16 = 0x203;
pub const err_hw_error: u16 = 0x204;
pub const err_null_ptr: u16 = 0x504;

pub const SetupPacket = extern struct {
    bm_request_type: u8,
    b_request: u8,
    w_value: u16,
    w_index: u16,
    w_length: u16,
};

pub const off_dvstctr0: usize = 0x008;
pub const off_cfifoctr: usize = 0x022;
pub const off_intenb1: usize = 0x032;
pub const off_brdyenb: usize = 0x036;
pub const off_nrdyenb: usize = 0x038;
pub const off_bempenb: usize = 0x03A;
pub const off_intsts1: usize = 0x042;
pub const off_brdysts: usize = 0x046;
pub const off_nrdysts: usize = 0x048;
pub const off_bempsts: usize = 0x04A;
pub const off_usbreq: usize = 0x054;
pub const off_usbval: usize = 0x056;
pub const off_usbindx: usize = 0x058;
pub const off_usbleng: usize = 0x05A;
pub const off_dcpcfg: usize = 0x05C;
pub const off_dcpmaxp: usize = 0x05E;
pub const off_dcpctr: usize = 0x060;

const devadd0_off: usize = 0x00D0;
pub const devadd_stride: usize = 2;
pub const usbspd_shift: u4 = 6;
pub const rhst_mask: u16 = 0x0007;

pub const dcp_pipe0_bit: u16 = 0x0001;
pub const setup_dir_in: u8 = 0x80;
pub const dcpmaxp_mxps: u16 = 0x007F;
pub const devsel_shift: u4 = 12;
pub const devsel_field_mask: u16 = 0x000F;
pub const pid_stall_bit: u16 = 0x0002;

pub const pid_nak: u16 = 0;
pub const pid_buf: u16 = 1;

pub const dcpcfg_dir: u16 = 1 << 4;
pub const dcpctr_ccpl: u16 = 1 << 2;
pub const dcpctr_sqset: u16 = 1 << 7;
const dcpctr_sureqclr: u16 = 1 << 11;
pub const dcpctr_sureq: u16 = 1 << 14;

pub const int1_sack: u16 = 1 << 4;
const int1_sign: u16 = 1 << 5;

pub const fifoctr_dtln: u16 = 0x0FFF;
pub const fifoctr_bclr: u16 = 0x4000;
pub const fifoctr_bval: u16 = 0x8000;

pub const ctrl_poll_limit: u32 = 2_000_000;

pub const Stage = enum(u8) {
    begin = 0,
    setup = 1,
    data_in = 2,
    data_pkt = 3,
    data_done = 4,
    status = 5,
    done = 6,
    data_out = 7,
};

pub fn programDevadd(reg: anytype, dev_addr: u8) void {
    const rhst = reg.read16(off_dvstctr0) & rhst_mask;
    const off = devadd0_off + (@as(usize, dev_addr) * devadd_stride);
    reg.write16(off, rhst << usbspd_shift);
}

fn waitSts(reg: anytype, off: usize, mask: u16) u16 {
    var i: u32 = 0;
    while (i < ctrl_poll_limit) : (i += 1) {
        if ((reg.read16(off) & mask) != 0) return ok;
    }
    return err_hw_timeout;
}

fn dcpInWait(ops: anytype, reg: anytype) u16 {
    var i: u32 = 0;
    while (i < ctrl_poll_limit) : (i += 1) {
        if ((reg.read16(off_brdysts) & dcp_pipe0_bit) != 0) return ok;
        if ((reg.read16(off_dcpctr) & pid_stall_bit) != 0) return err_hw_error;
        if ((reg.read16(off_nrdysts) & dcp_pipe0_bit) != 0) {
            reg.write16(off_nrdysts, ~dcp_pipe0_bit);
            ops.dcpPid(reg, pid_buf);
        }
    }
    return err_hw_timeout;
}

fn setupWait(ops: anytype, reg: anytype) u16 {
    if (!ops.isHosted()) {
        reg.write16(off_intsts1, ~(int1_sack | int1_sign));
    }
    reg.rmw16(off_dcpctr, dcpctr_sureq, 0);
    var i: u32 = 0;
    while (i < ctrl_poll_limit) : (i += 1) {
        const sts1 = reg.read16(off_intsts1);
        const got_sack = ops.evalIntsts1(reg, i, (sts1 & int1_sack) != 0);
        if (got_sack) {
            reg.write16(off_intsts1, ~int1_sack);
            return ok;
        }
        if ((sts1 & int1_sign) != 0) {
            reg.write16(off_intsts1, ~int1_sign);
            return err_hw_error;
        }
    }
    return err_hw_timeout;
}

fn ctrlSetup(ops: anytype, reg: anytype, setup: *const SetupPacket) u16 {
    if ((reg.read16(off_dcpctr) & dcpctr_sureq) != 0) {
        if (ops.isHs(reg)) {
            reg.rmw16(off_dcpctr, dcpctr_sureqclr, 0);
        }
        if ((reg.read16(off_dcpctr) & dcpctr_sureq) != 0) return err_busy;
    }
    ops.dcpPid(reg, pid_nak);
    reg.rmw16(off_dcpctr, 0, dcpctr_ccpl);

    const devsel: u8 = @truncate((reg.read16(off_dcpmaxp) >> devsel_shift) & devsel_field_mask);
    programDevadd(reg, devsel);

    if (ops.isHosted()) {
        reg.write16(off_bempsts, reg.read16(off_bempsts) & dcp_pipe0_bit);
        reg.write16(off_brdysts, reg.read16(off_brdysts) & dcp_pipe0_bit);
    } else {
        reg.write16(off_bempsts, ~dcp_pipe0_bit);
        reg.write16(off_brdysts, ~dcp_pipe0_bit);
    }

    const req: u16 = @as(u16, setup.bm_request_type) | (@as(u16, setup.b_request) << 8);
    reg.write16(off_usbreq, req);
    reg.write16(off_usbval, setup.w_value);
    reg.write16(off_usbindx, setup.w_index);
    reg.write16(off_usbleng, setup.w_length);
    reg.write16(off_intenb1, reg.read16(off_intenb1) | int1_sack | int1_sign);
    return setupWait(ops, reg);
}

fn ctrlDataIn(ops: anytype, reg: anytype, data: [*]u8, want: u16, mxps: u16, out_rx: *u16, stage: *volatile u8) u16 {
    var rx: u16 = 0;
    var done = false;
    ops.selectCfifo(reg, 0, false);
    reg.write16(off_cfifoctr, fifoctr_bclr);
    reg.write16(off_brdyenb, reg.read16(off_brdyenb) | dcp_pipe0_bit);
    reg.write16(off_nrdyenb, reg.read16(off_nrdyenb) | dcp_pipe0_bit);
    reg.rmw16(off_dcpctr, dcpctr_sqset, 0);
    ops.dcpPid(reg, pid_buf);

    while (!done) {
        const br = dcpInWait(ops, reg);
        if (br != ok) {
            ops.dcpPid(reg, pid_nak);
            return br;
        }
        stage.* = @backingInt(Stage.data_pkt);
        ops.selectCfifo(reg, 0, false);
        if (ops.waitFrdy(reg) != ok) {
            ops.dcpPid(reg, pid_nak);
            return err_hw_timeout;
        }
        const dtln = reg.read16(off_cfifoctr) & fifoctr_dtln;
        const room = want - rx;
        const chunk = @min(dtln, room);
        if (chunk > 0) ops.fifoRead(reg, data + rx, chunk);
        reg.write16(off_cfifoctr, fifoctr_bclr);
        rx += chunk;
        reg.write16(off_brdysts, ~dcp_pipe0_bit);
        if (dtln < mxps or rx >= want) done = true;
    }
    ops.dcpPid(reg, pid_nak);
    out_rx.* = rx;
    return ok;
}

fn ctrlDataOut(ops: anytype, reg: anytype, data: [*]const u8, want: u16, mxps: u16) u16 {
    reg.rmw16(off_dcpcfg, dcpcfg_dir, 0);
    ops.selectCfifo(reg, 0, true);
    reg.write16(off_cfifoctr, fifoctr_bclr);
    reg.rmw16(off_dcpctr, dcpctr_sqset, 0);
    reg.write16(off_bempsts, ~dcp_pipe0_bit);
    reg.write16(off_bempenb, reg.read16(off_bempenb) | dcp_pipe0_bit);

    const step: u16 = if (mxps == 0) 1 else mxps;
    var off: u16 = 0;
    while (off < want) {
        var chunk = want - off;
        if (chunk > step) chunk = step;
        const perr = ops.dcpPushChunk(reg, data + off, chunk);
        if (perr != ok) {
            ops.dcpPid(reg, pid_nak);
            return perr;
        }
        ops.dcpPid(reg, pid_buf);
        _ = waitSts(reg, off_bempsts, dcp_pipe0_bit);
        reg.write16(off_bempsts, ~dcp_pipe0_bit);
        off += chunk;
    }
    ops.dcpPid(reg, pid_nak);
    return ok;
}

fn ctrlStatus(ops: anytype, reg: anytype, write_zlp: bool) u16 {
    reg.write16(off_bempsts, ~dcp_pipe0_bit);
    reg.write16(off_brdysts, ~dcp_pipe0_bit);
    reg.write16(off_bempenb, reg.read16(off_bempenb) | dcp_pipe0_bit);
    reg.write16(off_brdyenb, reg.read16(off_brdyenb) | dcp_pipe0_bit);
    if (!write_zlp) reg.rmw16(off_dcpcfg, 0, dcpcfg_dir);
    reg.rmw16(off_dcpctr, dcpctr_sqset, 0);
    ops.selectCfifo(reg, 0, write_zlp);
    if (write_zlp) {
        reg.write16(off_cfifoctr, fifoctr_bval);
        ops.dcpPid(reg, pid_buf);
        reg.rmw16(off_dcpctr, dcpctr_ccpl, 0);
        _ = waitSts(reg, off_bempsts, dcp_pipe0_bit);
        ops.dcpPid(reg, pid_nak);
        reg.rmw16(off_dcpctr, 0, dcpctr_ccpl);
        return ok;
    }
    reg.write16(off_cfifoctr, fifoctr_bclr);
    reg.write16(off_nrdysts, ~dcp_pipe0_bit);
    ops.dcpPid(reg, pid_buf);
    reg.rmw16(off_dcpctr, dcpctr_ccpl, 0);
    const ierr = dcpInWait(ops, reg);
    ops.dcpPid(reg, pid_nak);
    reg.rmw16(off_dcpctr, 0, dcpctr_ccpl);
    reg.write16(off_cfifoctr, fifoctr_bclr);
    reg.write16(off_brdysts, ~dcp_pipe0_bit);
    return ierr;
}

pub fn dcpOutArm(ops: anytype, speed: u8) u16 {
    const reg = ops.pick(speed) orelse return err_invalid_arg;
    ops.dcpPid(reg, pid_nak);
    reg.rmw16(off_dcpcfg, 0, dcpcfg_dir);
    reg.rmw16(off_dcpctr, 0, dcpctr_ccpl);
    ops.selectCfifo(reg, 0, false);
    reg.write16(off_cfifoctr, fifoctr_bclr);
    reg.write16(off_brdysts, ~dcp_pipe0_bit);
    reg.rmw16(off_dcpctr, dcpctr_sqset, 0);
    reg.write16(off_brdyenb, reg.read16(off_brdyenb) | dcp_pipe0_bit);
    ops.dcpPid(reg, pid_buf);
    if ((reg.read16(off_brdyenb) & dcp_pipe0_bit) == 0) return err_hw_timeout;
    return ok;
}

pub fn dcpOutRead(ops: anytype, speed: u8, buf_opt: ?[*]u8, cap: u16, out_rx_opt: ?*u16) u16 {
    const reg = ops.pick(speed) orelse return err_invalid_arg;
    const buf = buf_opt orelse return err_invalid_arg;
    const out_rx = out_rx_opt orelse return err_invalid_arg;
    out_rx.* = 0;
    if ((reg.read16(off_brdysts) & dcp_pipe0_bit) == 0) return err_no_data;

    reg.write16(off_brdyenb, reg.read16(off_brdyenb) & ~dcp_pipe0_bit);
    reg.write16(off_brdysts, ~dcp_pipe0_bit);
    ops.selectCfifo(reg, 0, false);
    if (ops.waitFrdy(reg) != ok) {
        ops.dcpPid(reg, pid_nak);
        return err_hw_timeout;
    }
    const dtln = reg.read16(off_cfifoctr) & fifoctr_dtln;
    const copy = @min(dtln, cap);
    if (copy > 0) {
        ops.fifoRead(reg, buf, copy);
    }
    if (dtln == 0 or copy < dtln) {
        reg.write16(off_cfifoctr, fifoctr_bclr);
    }
    out_rx.* = copy;
    ops.dcpPid(reg, pid_nak);
    return ok;
}

pub fn controlXfer(
    ops: anytype,
    speed: u8,
    setup_opt: ?*const SetupPacket,
    data_opt: ?[*]u8,
    data_len: u16,
    out_received: ?*u16,
    stage: *volatile u8,
) u16 {
    const setup = setup_opt orelse {
        ops.err("host_control_xfer: setup");
        return err_null_ptr;
    };
    const reg = ops.pick(speed) orelse return err_invalid_arg;
    stage.* = @backingInt(Stage.begin);
    const serr = ctrlSetup(ops, reg, setup);
    if (serr != ok) return serr;

    stage.* = @backingInt(Stage.setup);
    var rx: u16 = 0;
    const is_read = setup.w_length > 0 and (setup.bm_request_type & setup_dir_in) != 0 and data_opt != null;
    const mxps = reg.read16(off_dcpmaxp) & dcpmaxp_mxps;
    const want = @min(setup.w_length, data_len);

    if (setup.w_length > 0 and !is_read) {
        if (data_opt) |d| {
            stage.* = @backingInt(Stage.data_out);
            const oerr = ctrlDataOut(ops, reg, d, want, mxps);
            if (oerr != ok) return oerr;
            stage.* = @backingInt(Stage.data_done);
        }
    } else if (is_read) {
        if (data_opt) |d| {
            stage.* = @backingInt(Stage.data_in);
            const derr = ctrlDataIn(ops, reg, d, want, mxps, &rx, stage);
            if (derr != ok) return derr;
            stage.* = @backingInt(Stage.data_done);
        }
    }
    if (out_received) |out| out.* = rx;

    stage.* = @backingInt(Stage.status);
    const sterr = ctrlStatus(ops, reg, is_read);
    if (sterr == ok) stage.* = @backingInt(Stage.done);
    return sterr;
}

const std = @import("std");
const hc = @This();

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
    pub const err = mmio_bus.NoopOps.err;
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

test "ctrlDataIn and dcpOutRead clamp reported lengths to buffer capacity" {
    var ops = FakeOps{};
    var stage: u8 = 0;
    var small: [8]u8 = @splat(0xEE);
    var rx: u16 = 0;

    ops.hs.write16(hc.off_dcpmaxp, 64);
    ops.hs.write16(hc.off_brdysts, hc.dcp_pipe0_bit);
    ops.hs.write16(hc.off_bempsts, hc.dcp_pipe0_bit);
    ops.dtln_on_in = 32;
    ops.auto_sts = true;
    for (&ops.fifo_rx, 0..) |*b, i| b.* = @intCast(i + 1);
    const req = hc.SetupPacket{ .bm_request_type = 0x80, .b_request = 0x06, .w_value = 0x0100, .w_index = 0, .w_length = 32 };
    try std.testing.expectEqual(hc.ok, hc.controlXfer(&ops, 1, &req, &small, small.len, &rx, &stage));
    try std.testing.expectEqual(@as(u16, 8), rx);
    try std.testing.expectEqualSlices(u8, &.{ 1, 2, 3, 4, 5, 6, 7, 8 }, &small);

    var out4: [4]u8 = @splat(0);
    ops.hs.write16(hc.off_brdysts, hc.dcp_pipe0_bit);
    ops.dtln_on_in = 16;
    try std.testing.expectEqual(hc.ok, hc.dcpOutRead(&ops, 1, &out4, out4.len, &rx));
    try std.testing.expectEqual(@as(u16, 4), rx);
    try std.testing.expectEqualSlices(u8, &.{ 1, 2, 3, 4 }, &out4);
    try std.testing.expectEqual(hc.fifoctr_bclr, ops.hs.read16(hc.off_cfifoctr));
}
