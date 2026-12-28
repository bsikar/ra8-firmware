//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for USB transfer primitives.

const common = @import("hal_common.zig");
const core = @import("internal/usb_core.zig");
const xfer = @import("internal/usb_xfer.zig");

const tag = "USB";

const usb_core = @import("usb_core.zig");
const do_pick = usb_core.pick;
const select_cfifo = usb_core.selectCfifo;
const wait_frdy = usb_core.waitFrdy;
const fifo_write = usb_core.fifoWrite;
const fifo_read = usb_core.fifoRead;
const dcp_push_chunk = usb_core.dcpPushChunk;
const pipe_pid = usb_core.pipePid;
const dcp_pid = usb_core.dcpPid;

pub const ra8_dcp_push_count_slot = common.SharedVar(u32, "__ra8_hal_usb_xfer_ra8_dcp_push_count", 0);
pub const ra8_dcp_dcpctr_pre_push_slot = common.SharedVar(u16, "__ra8_hal_usb_xfer_ra8_dcp_dcpctr_pre_push", 0);
pub const ra8_dcp_dcpctr_post_push_slot = common.SharedVar(u16, "__ra8_hal_usb_xfer_ra8_dcp_dcpctr_post_push", 0);
pub const ra8_dcp_cfifoctr_pre_slot = common.SharedVar(u16, "__ra8_hal_usb_xfer_ra8_dcp_cfifoctr_pre", 0);
pub const ra8_dcp_cfifoctr_post_slot = common.SharedVar(u16, "__ra8_hal_usb_xfer_ra8_dcp_cfifoctr_post", 0);
pub const ra8_dcp_last_len_slot = common.SharedVar(u16, "__ra8_hal_usb_xfer_ra8_dcp_last_len", 0);
pub const g_dcp_last_err_slot = common.SharedExternVar(u8, "g_dcp_last_err", 0);

pub const probes_slot = common.SharedVar(xfer.DcpProbes, "__ra8_hal_usb_xfer_probes", .{});

fn syncOutProbes() void {
    @as(*volatile u32, @ptrCast(&ra8_dcp_push_count_slot.ptr().*)).* = probes_slot.ptr().*.push_count;
    @as(*volatile u16, @ptrCast(&ra8_dcp_dcpctr_pre_push_slot.ptr().*)).* = probes_slot.ptr().*.dcpctr_pre_push;
    @as(*volatile u16, @ptrCast(&ra8_dcp_dcpctr_post_push_slot.ptr().*)).* = probes_slot.ptr().*.dcpctr_post_push;
    @as(*volatile u16, @ptrCast(&ra8_dcp_cfifoctr_pre_slot.ptr().*)).* = probes_slot.ptr().*.cfifoctr_pre;
    @as(*volatile u16, @ptrCast(&ra8_dcp_cfifoctr_post_slot.ptr().*)).* = probes_slot.ptr().*.cfifoctr_post;
    @as(*volatile u16, @ptrCast(&ra8_dcp_last_len_slot.ptr().*)).* = probes_slot.ptr().*.last_len;
    @as(*volatile u8, @ptrCast(&g_dcp_last_err_slot.ptr().*)).* = probes_slot.ptr().*.last_err;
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
        const ptr = do_pick(speed) orelse return null;
        return .{ .ptr = ptr };
    }
    pub fn selectCfifo(_: Ops, reg: Reg, pipe_num: u16, is_in_dir: bool) void {
        select_cfifo(reg.ptr, pipe_num, is_in_dir);
    }
    pub fn waitFrdy(_: Ops, reg: Reg) u16 {
        return wait_frdy(reg.ptr);
    }
    pub fn fifoWrite(_: Ops, reg: Reg, data: ?[*]const u8, len: u16) void {
        fifo_write(reg.ptr, data, len);
    }
    pub fn fifoRead(_: Ops, reg: Reg, data: [*]u8, len: u16) void {
        fifo_read(reg.ptr, data, len);
    }
    pub fn dcpPushChunk(_: Ops, reg: Reg, p: ?[*]const u8, n: u16) u16 {
        return dcp_push_chunk(reg.ptr, p, n);
    }
    pub fn pipePid(_: Ops, reg: Reg, pipe_num: u8, pid: u16) void {
        pipe_pid(reg.ptr, pipe_num, pid);
    }
    pub fn dcpPid(_: Ops, reg: Reg, pid: u16) void {
        dcp_pid(reg.ptr, pid);
    }
    pub const err = common.Log(tag).err;
    pub const errVal = common.Log(tag).errVal;
};

pub fn ra8_usb_queue_in(speed: u8, pipe_num: u8, data: ?[*]const u8, len: u16) u16 {
    return xfer.queueIn(Ops{}, speed, pipe_num, data, len);
}

pub fn ra8_usb_dcp_in_data(speed: u8, data: ?[*]const u8, len: u16) u16 {
    probes_slot.ptr().*.last_err = g_dcp_last_err_slot.ptr().*;
    const r = xfer.dcpInData(Ops{}, speed, data, len, &probes_slot.ptr().*);
    syncOutProbes();
    return r;
}

pub fn ra8_usb_queue_out(
    speed: u8,
    pipe_num: u8,
    out_buf: ?[*]u8,
    inout_len: ?*u16,
    rearm: bool,
) u16 {
    return xfer.queueOut(Ops{}, speed, pipe_num, out_buf, inout_len, rearm);
}

pub fn ra8_usb_rearm_out_pipe(speed: u8, pipe_num: u8) u16 {
    return xfer.rearmOutPipe(Ops{}, speed, pipe_num);
}

pub fn ra8_usb_park_out_pipe(speed: u8, pipe_num: u8) u16 {
    return xfer.parkOutPipe(Ops{}, speed, pipe_num);
}

pub fn ra8_usb_read_setup_if_valid(speed: u8, out_setup: ?*core.SetupPacket) u16 {
    return xfer.readSetupIfValid(Ops{}, speed, out_setup);
}

pub fn ra8_usb_read_setup_unconditional(speed: u8, out_setup: ?*core.SetupPacket) u16 {
    return xfer.readSetupUnconditional(Ops{}, speed, out_setup);
}

pub fn ra8_usb_control_response(speed: u8, accept: bool) u16 {
    return xfer.controlResponse(Ops{}, speed, accept);
}
