//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB device-mode transfers (CFIFO queue IN/OUT, DCP IN, SETUP drain,
//! pipe rearm/park, control response — was ra8_usb_xfer.c).

const core = @import("usb_core.zig");

pub const err_invalid_arg: u16 = 0x103;
pub const err_no_data: u16 = 0x10A;
pub const err_null_ptr: u16 = 0x504;

pub const intsts0_mask_valid: u16 = 0x0008;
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
    reg.write16(core.off_intsts0, reg.read16(core.off_intsts0) & ~intsts0_mask_valid);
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
