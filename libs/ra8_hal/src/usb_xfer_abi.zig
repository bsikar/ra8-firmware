//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for USB transfer primitives (was ra8_usb_xfer.c).

const common = @import("abi_common.zig");
const core = @import("internal/usb_core.zig");
const xfer = @import("internal/usb_xfer.zig");

const tag = "USB";

extern fn priv_pick(speed: u8) ?*volatile anyopaque;
extern fn priv_select_cfifo(reg: *volatile anyopaque, pipe_num: u16, is_in_dir: bool) void;
extern fn priv_wait_frdy(reg: *volatile anyopaque) u16;
extern fn priv_fifo_write(reg: *volatile anyopaque, data: ?[*]const u8, len: u16) void;
extern fn priv_fifo_read(reg: *volatile anyopaque, data: [*]u8, len: u16) void;
extern fn priv_dcp_push_chunk(reg: *volatile anyopaque, p: ?[*]const u8, n: u16) u16;
extern fn priv_pipe_pid(reg: *volatile anyopaque, pipe_num: u8, pid: u16) void;
extern fn priv_dcp_pid(reg: *volatile anyopaque, pid: u16) void;

export var g_dcp_push_count: u32 = 0;
export var g_dcp_dcpctr_pre_push: u16 = 0;
export var g_dcp_dcpctr_post_push: u16 = 0;
export var g_dcp_cfifoctr_pre: u16 = 0;
export var g_dcp_cfifoctr_post: u16 = 0;
export var g_dcp_last_len: u16 = 0;
export var g_dcp_last_err: u8 = 0;

var s_probes: xfer.DcpProbes = .{};

fn syncOutProbes() void {
    @as(*volatile u32, @ptrCast(&g_dcp_push_count)).* = s_probes.push_count;
    @as(*volatile u16, @ptrCast(&g_dcp_dcpctr_pre_push)).* = s_probes.dcpctr_pre_push;
    @as(*volatile u16, @ptrCast(&g_dcp_dcpctr_post_push)).* = s_probes.dcpctr_post_push;
    @as(*volatile u16, @ptrCast(&g_dcp_cfifoctr_pre)).* = s_probes.cfifoctr_pre;
    @as(*volatile u16, @ptrCast(&g_dcp_cfifoctr_post)).* = s_probes.cfifoctr_post;
    @as(*volatile u16, @ptrCast(&g_dcp_last_len)).* = s_probes.last_len;
    @as(*volatile u8, @ptrCast(&g_dcp_last_err)).* = s_probes.last_err;
}

const Reg = struct {
    ptr: *volatile anyopaque,

    pub fn read16(self: Reg, off: usize) u16 {
        return @as(*volatile u16, @ptrFromInt(@intFromPtr(self.ptr) + off)).*;
    }
    pub fn write16(self: Reg, off: usize, val: u16) void {
        @as(*volatile u16, @ptrFromInt(@intFromPtr(self.ptr) + off)).* = val;
    }
    pub fn rmw16(self: Reg, off: usize, set_mask: u16, clr_mask: u16) void {
        const r: *volatile u16 = @ptrFromInt(@intFromPtr(self.ptr) + off);
        r.* = (r.* & ~clr_mask) | set_mask;
    }
};

const Ops = struct {
    pub fn pick(_: Ops, speed: u8) ?Reg {
        const ptr = priv_pick(speed) orelse return null;
        return .{ .ptr = ptr };
    }
    pub fn selectCfifo(_: Ops, reg: Reg, pipe_num: u16, is_in_dir: bool) void {
        priv_select_cfifo(reg.ptr, pipe_num, is_in_dir);
    }
    pub fn waitFrdy(_: Ops, reg: Reg) u16 {
        return priv_wait_frdy(reg.ptr);
    }
    pub fn fifoWrite(_: Ops, reg: Reg, data: ?[*]const u8, len: u16) void {
        priv_fifo_write(reg.ptr, data, len);
    }
    pub fn fifoRead(_: Ops, reg: Reg, data: [*]u8, len: u16) void {
        priv_fifo_read(reg.ptr, data, len);
    }
    pub fn dcpPushChunk(_: Ops, reg: Reg, p: ?[*]const u8, n: u16) u16 {
        return priv_dcp_push_chunk(reg.ptr, p, n);
    }
    pub fn pipePid(_: Ops, reg: Reg, pipe_num: u8, pid: u16) void {
        priv_pipe_pid(reg.ptr, pipe_num, pid);
    }
    pub fn dcpPid(_: Ops, reg: Reg, pid: u16) void {
        priv_dcp_pid(reg.ptr, pid);
    }
    pub fn err(_: Ops, msg: [*:0]const u8) void {
        common.ra8_log_emit_error(tag, msg);
    }
    pub fn errVal(_: Ops, msg: [*:0]const u8, val: u32) void {
        common.ra8_log_emit_error_val(tag, msg, val);
    }
};

export fn ra8_usb_queue_in(speed: u8, pipe_num: u8, data: ?[*]const u8, len: u16) u16 {
    return xfer.queueIn(Ops{}, speed, pipe_num, data, len);
}

export fn ra8_usb_dcp_in_data(speed: u8, data: ?[*]const u8, len: u16) u16 {
    s_probes.last_err = g_dcp_last_err;
    const r = xfer.dcpInData(Ops{}, speed, data, len, &s_probes);
    syncOutProbes();
    return r;
}

export fn ra8_usb_queue_out(
    speed: u8,
    pipe_num: u8,
    out_buf: ?[*]u8,
    inout_len: ?*u16,
    rearm: bool,
) u16 {
    return xfer.queueOut(Ops{}, speed, pipe_num, out_buf, inout_len, rearm);
}

export fn ra8_usb_rearm_out_pipe(speed: u8, pipe_num: u8) u16 {
    return xfer.rearmOutPipe(Ops{}, speed, pipe_num);
}

export fn ra8_usb_park_out_pipe(speed: u8, pipe_num: u8) u16 {
    return xfer.parkOutPipe(Ops{}, speed, pipe_num);
}

export fn ra8_usb_read_setup_if_valid(speed: u8, out_setup: ?*core.SetupPacket) u16 {
    return xfer.readSetupIfValid(Ops{}, speed, out_setup);
}

export fn ra8_usb_read_setup_unconditional(speed: u8, out_setup: ?*core.SetupPacket) u16 {
    return xfer.readSetupUnconditional(Ops{}, speed, out_setup);
}

export fn ra8_usb_control_response(speed: u8, accept: bool) u16 {
    return xfer.controlResponse(Ops{}, speed, accept);
}
