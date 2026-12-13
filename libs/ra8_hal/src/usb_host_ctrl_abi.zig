//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for USB host control transfers and DCP OUT arm/read
//! (was ra8_usb_host_ctrl.c).

const common = @import("abi_common.zig");
const hc = @import("internal/usb_host_ctrl.zig");

const tag = "USB";

extern fn priv_pick(speed: u8) ?*volatile anyopaque;
extern fn priv_is_hs(reg: ?*const volatile anyopaque) bool;
extern fn priv_dcp_pid(reg: *volatile anyopaque, pid: u16) void;
extern fn priv_select_cfifo(reg: *volatile anyopaque, pipe_num: u16, is_in_dir: bool) void;
extern fn priv_wait_frdy(reg: *volatile anyopaque) u16;
extern fn priv_fifo_read(reg: *volatile anyopaque, data: [*]u8, len: u16) void;
extern fn priv_dcp_push_chunk(reg: *volatile anyopaque, p: ?[*]const u8, n: u16) u16;

var s_host_ctrl_stage: u8 = 0;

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
    pub fn isHs(_: Ops, reg: Reg) bool {
        return priv_is_hs(reg.ptr);
    }
    pub fn isHosted(_: Ops) bool {
        return common.hosted;
    }
    pub fn evalIntsts1(_: Ops, reg: Reg, iter: u32, cond: bool) bool {
        const ptr: *const volatile u16 = @ptrFromInt(@intFromPtr(reg.ptr) + hc.off_intsts1);
        return common.waitEval(ptr, iter, cond);
    }
    pub fn dcpPid(_: Ops, reg: Reg, pid: u16) void {
        priv_dcp_pid(reg.ptr, pid);
    }
    pub fn selectCfifo(_: Ops, reg: Reg, pipe_num: u16, is_in_dir: bool) void {
        priv_select_cfifo(reg.ptr, pipe_num, is_in_dir);
    }
    pub fn waitFrdy(_: Ops, reg: Reg) u16 {
        return priv_wait_frdy(reg.ptr);
    }
    pub fn fifoRead(_: Ops, reg: Reg, data: [*]u8, len: u16) void {
        priv_fifo_read(reg.ptr, data, len);
    }
    pub fn dcpPushChunk(_: Ops, reg: Reg, p: ?[*]const u8, n: u16) u16 {
        return priv_dcp_push_chunk(reg.ptr, p, n);
    }
    pub fn err(_: Ops, msg: [*:0]const u8) void {
        common.ra8_log_emit_error(tag, msg);
    }
};

export fn ra8_usb_host_ctrl_stage() u8 {
    return @as(*const volatile u8, @ptrCast(&s_host_ctrl_stage)).*;
}

export fn priv_host_program_devadd(reg: *volatile anyopaque, dev_addr: u8) void {
    hc.programDevadd(Reg{ .ptr = reg }, dev_addr);
}

export fn ra8_usb_dcp_out_arm(speed: u8) u16 {
    return hc.dcpOutArm(Ops{}, speed);
}

export fn ra8_usb_dcp_out_read(speed: u8, buf: ?[*]u8, cap: u16, out_rx: ?*u16) u16 {
    return hc.dcpOutRead(Ops{}, speed, buf, cap, out_rx);
}

export fn ra8_usb_host_control_xfer(
    speed: u8,
    setup: ?*const hc.SetupPacket,
    data: ?[*]u8,
    data_len: u16,
    out_received: ?*u16,
) u16 {
    return hc.controlXfer(Ops{}, speed, setup, data, data_len, out_received, @ptrCast(&s_host_ctrl_stage));
}
