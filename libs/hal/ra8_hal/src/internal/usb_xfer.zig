//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB device-mode transfers (CFIFO queue IN/OUT, DCP IN, SETUP drain,
//! pipe rearm/park, control response).

const mmio_bus = @import("mmio_bus.zig");
const core = @import("usb_core.zig");

pub const err_invalid_arg: u16 = 0x103;
pub const err_no_data: u16 = 0x10A;
pub const err_null_ptr: u16 = 0x504;

const intsts0_mask_valid: u16 = 0x0008;
pub const dcpctr_ccpl: u16 = 1 << 2;

pub const DcpProbes = struct {
    push_count: u32 = 0,
    dcpctr_pre_push: u16 = 0,
    dcpctr_post_push: u16 = 0,
    cfifoctr_pre: u16 = 0,
    cfifoctr_post: u16 = 0,
    last_len: u16 = 0,
    last_err: u8 = 0,
};

pub fn queueIn(ops: anytype, speed: u8, pipe_num: u8, data: ?[*]const u8, len: u16) u16 {
    const reg = ops.pick(speed) orelse return err_invalid_arg;
    if (pipe_num == 0 or pipe_num > core.max_pipe_num) return err_invalid_arg;
    if (len > core.pipe_max_packet or (data == null and len != 0)) return err_invalid_arg;

    ops.selectCfifo(reg, pipe_num, true);
    const ready = ops.waitFrdy(reg);
    if (ready != core.ok) {
        ops.errVal("queue_in: FRDY timeout", ready);
        return ready;
    }
    if (len > 0) {
        ops.fifoWrite(reg, data, len);
    }
    reg.write16(core.off_cfifoctr, core.fifoctr_bval);
    ops.pipePid(reg, pipe_num, core.pid_buf);
    return core.ok;
}

fn dcpInPayload(ops: anytype, reg: anytype, data: ?[*]const u8, len: u16) u16 {
    const base = data orelse return err_invalid_arg;
    var remaining = len;
    var offset: usize = 0;
    var pid_raised = false;
    while (remaining > 0) {
        const chunk: u16 = if (remaining > core.dcp_max_packet) core.dcp_max_packet else remaining;
        const pushed = ops.dcpPushChunk(reg, base + offset, chunk);
        if (pushed != core.ok) {
            ops.errVal("dcp_in_data: chunk push failed", pushed);
            return pushed;
        }
        if (!pid_raised) {
            ops.dcpPid(reg, core.pid_buf);
            pid_raised = true;
        }
        offset += chunk;
        remaining -= chunk;
    }
    return core.ok;
}

fn dcpInZlp(ops: anytype, reg: anytype) u16 {
    const ready = ops.waitFrdy(reg);
    if (ready != core.ok) {
        ops.errVal("dcp_in_data: FRDY timeout (zlp)", ready);
        return ready;
    }
    reg.write16(core.off_cfifoctr, core.fifoctr_bval);
    ops.dcpPid(reg, core.pid_buf);
    return core.ok;
}

pub fn dcpInData(
    ops: anytype,
    speed: u8,
    data: ?[*]const u8,
    len: u16,
    probes: *volatile DcpProbes,
) u16 {
    const reg = ops.pick(speed) orelse {
        probes.last_err = 2;
        return err_invalid_arg;
    };
    if (data == null and len != 0) {
        probes.last_err = 2;
        return err_invalid_arg;
    }
    probes.push_count +%= 1;
    probes.last_len = len;
    probes.dcpctr_pre_push = reg.read16(core.off_dcpctr);

    ops.selectCfifo(reg, 0, true);
    probes.cfifoctr_pre = reg.read16(core.off_cfifoctr);
    reg.write16(core.off_cfifoctr, core.fifoctr_bclr);

    const err = if (len == 0) dcpInZlp(ops, reg) else dcpInPayload(ops, reg, data, len);
    probes.cfifoctr_post = reg.read16(core.off_cfifoctr);
    probes.dcpctr_post_push = reg.read16(core.off_dcpctr);
    probes.last_err = if (err == core.ok) 0 else 1;
    return err;
}

pub fn queueOut(
    ops: anytype,
    speed: u8,
    pipe_num: u8,
    out_buf: ?[*]u8,
    inout_len: ?*u16,
    rearm: bool,
) u16 {
    const reg = ops.pick(speed) orelse return err_invalid_arg;
    const buf = out_buf orelse return err_null_ptr;
    const len_ptr = inout_len orelse return err_null_ptr;
    if (pipe_num == 0 or pipe_num > core.max_pipe_num) return err_invalid_arg;
    if (len_ptr.* == 0 or len_ptr.* > core.pipe_max_packet) return err_invalid_arg;

    const pipe_bit: u16 = @as(u16, 1) << @intCast(pipe_num);
    if ((reg.read16(core.off_brdysts) & pipe_bit) == 0) {
        len_ptr.* = 0;
        return err_no_data;
    }

    reg.write16(core.off_brdysts, ~pipe_bit);
    ops.selectCfifo(reg, pipe_num, false);
    const ready = ops.waitFrdy(reg);
    if (ready != core.ok) {
        ops.errVal("queue_out: FRDY timeout", ready);
        return ready;
    }

    const available = reg.read16(core.off_cfifoctr) & core.fifoctr_dtln;
    if (available == 0) {
        reg.write16(core.off_cfifoctr, core.fifoctr_bclr);
        len_ptr.* = 0;
        return err_no_data;
    }
    const take = @min(available, len_ptr.*);
    ops.fifoRead(reg, buf, take);
    len_ptr.* = take;
    if (rearm) {
        ops.pipePid(reg, pipe_num, core.pid_buf);
    }
    return core.ok;
}

pub fn rearmOutPipe(ops: anytype, speed: u8, pipe_num: u8) u16 {
    const reg = ops.pick(speed) orelse return err_invalid_arg;
    if (pipe_num == 0 or pipe_num > core.max_pipe_num) return err_invalid_arg;
    const pipe_bit: u16 = @as(u16, 1) << @intCast(pipe_num);
    reg.write16(core.off_nrdysts, ~pipe_bit);
    ops.pipePid(reg, pipe_num, core.pid_buf);
    return core.ok;
}

pub fn parkOutPipe(ops: anytype, speed: u8, pipe_num: u8) u16 {
    const reg = ops.pick(speed) orelse return err_invalid_arg;
    if (pipe_num == 0 or pipe_num > core.max_pipe_num) return err_invalid_arg;
    ops.pipePid(reg, pipe_num, core.pid_nak);
    return core.ok;
}

fn drainSetupRegs(reg: anytype, out: *core.SetupPacket) void {
    const req = reg.read16(core.off_usbreq);
    out.bm_request_type = @truncate(req);
    out.b_request = @truncate(req >> 8);
    out.w_value = reg.read16(core.off_usbval);
    out.w_index = reg.read16(core.off_usbindx);
    out.w_length = reg.read16(core.off_usbleng);
    // Race-free W0C clear of VALID only; write 1 to all other bits
    // (HUM Ch 36.2.16 p 1987 Note 1, R01UH1065EJ).
    reg.write16(core.off_intsts0, ~intsts0_mask_valid);
}

pub fn readSetupIfValid(ops: anytype, speed: u8, out_setup: ?*core.SetupPacket) u16 {
    const out = out_setup orelse {
        ops.err("read_setup_if_valid: out_setup");
        return err_null_ptr;
    };
    const reg = ops.pick(speed) orelse return err_invalid_arg;
    if ((reg.read16(core.off_intsts0) & intsts0_mask_valid) == 0) return err_no_data;
    drainSetupRegs(reg, out);
    return core.ok;
}

pub fn readSetupUnconditional(ops: anytype, speed: u8, out_setup: ?*core.SetupPacket) u16 {
    const out = out_setup orelse {
        ops.err("read_setup_unconditional: out_setup");
        return err_null_ptr;
    };
    const reg = ops.pick(speed) orelse return err_invalid_arg;
    drainSetupRegs(reg, out);
    return core.ok;
}

pub fn controlResponse(ops: anytype, speed: u8, accept: bool) u16 {
    const reg = ops.pick(speed) orelse return err_invalid_arg;
    if (!accept) {
        ops.dcpPid(reg, core.pid_stall);
        return core.ok;
    }
    ops.dcpPid(reg, core.pid_buf);
    reg.rmw16(core.off_dcpctr, dcpctr_ccpl, 0);
    return core.ok;
}

const std = @import("std");
const xfer = @This();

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
    pub const err = mmio_bus.NoopOps.err;
    pub const errVal = mmio_bus.NoopOps.errVal;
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

test "drainSetupRegs clears VALID via race-free W0C write ~VALID" {
    var ops = FakeOps{};
    var setup: SetupPacket = undefined;
    // Only VALID is set; other W0C bits (CTRT/DVST/SOFR/RESM/VBINT) are 0.
    ops.fs.write16(0x040, xfer.intsts0_mask_valid);
    ops.fs.write16(0x054, 0x0500);
    try std.testing.expectEqual(@as(u16, 0), xfer.readSetupIfValid(&ops, 0, @ptrCast(&setup)));
    try std.testing.expectEqual(~xfer.intsts0_mask_valid, ops.fs.read16(0x040));

    ops.fs.write16(0x040, 0x0000);
    try std.testing.expectEqual(@as(u16, 0), xfer.readSetupUnconditional(&ops, 0, @ptrCast(&setup)));
    try std.testing.expectEqual(~xfer.intsts0_mask_valid, ops.fs.read16(0x040));
}
