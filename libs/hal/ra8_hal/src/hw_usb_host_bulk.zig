//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the USB host bulk entry points (RA8FW-753). Logic is in internal/usb_host_bulk.zig; the shared
//! pipe/FIFO helpers stay C in ra8_usb and ra8_usb_host_ctrl.

const common = @import("hal_common.zig");
const hb = @import("internal/usb_host_bulk.zig");

const tag = "USB";

const usb_core = @import("usb_core.zig");
const host_ctrl_mod = @import("internal/usb_host_ctrl.zig");
const do_pick = usb_core.pick;
fn host_program_devadd(reg: *volatile anyopaque, dev_addr: u8) void {
    const HcReg = struct {
        ptr: *volatile anyopaque,
        pub fn read16(self: @This(), off: usize) u16 {
            return @as(*volatile u16, @ptrFromInt(@intFromPtr(self.ptr) + off)).*;
        }
        pub fn write16(self: @This(), off: usize, val: u16) void {
            @as(*volatile u16, @ptrFromInt(@intFromPtr(self.ptr) + off)).* = val;
        }
        pub fn rmw16(self: @This(), off: usize, set_mask: u16, clr_mask: u16) void {
            const p: *volatile u16 = @ptrFromInt(@intFromPtr(self.ptr) + off);
            p.* = (p.* & ~clr_mask) | set_mask;
        }
    };
    host_ctrl_mod.programDevadd(HcReg{ .ptr = reg }, dev_addr);
}
const pipe_quiesce = usb_core.pipeQuiesce;
const pipecfg_word = usb_core.pipecfgWord;
const pipebuf_word = usb_core.pipebufWord;
const do_rmw16 = usb_core.rmw16;
const pipe_pid = usb_core.pipePid;
const select_cfifo = usb_core.selectCfifo;
const wait_frdy = usb_core.waitFrdy;
const fifo_read = usb_core.fifoRead;
inline fn ra8_usb_queue_in(_p0: u8, _p1: u8, _p2: ?[*]const u8, _p3: u16) u16 {
    const target = @import("usb_xfer.zig").ra8_usb_queue_in;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1), common.coerceArg(P[2].?, _p2), common.coerceArg(P[3].?, _p3)));
}

fn regs(base: usize) *anyopaque {
    return @ptrFromInt(base);
}

const Hw = struct {
    pub fn pick(_: Hw, speed: u8) ?usize {
        return @intFromPtr(do_pick(speed) orelse return null);
    }
    pub fn programDevadd(_: Hw, base: usize, dev_addr: u8) void {
        host_program_devadd(regs(base), dev_addr);
    }
    pub fn pipeQuiesce(_: Hw, base: usize, pipe: u8) void {
        pipe_quiesce(regs(base), pipe);
    }
    pub fn pipecfgWord(_: Hw, ep: u8, dir: u8, ep_type: u8, dblb: bool) u16 {
        return pipecfg_word(ep, dir, ep_type, dblb);
    }
    pub fn pipebufWord(_: Hw, pipe: u8, max_packet: u16) u16 {
        return pipebuf_word(pipe, max_packet);
    }
    pub fn rmw16(_: Hw, reg: *volatile u16, set: u16, clr: u16) void {
        do_rmw16(reg, set, clr);
    }
    pub fn pipePid(_: Hw, base: usize, pipe: u8, pid: u16) void {
        pipe_pid(regs(base), pipe, pid);
    }
    pub fn selectCfifo(_: Hw, base: usize, pipe: u8, is_in: bool) void {
        select_cfifo(regs(base), pipe, is_in);
    }
    pub fn waitFrdy(_: Hw, base: usize) u16 {
        return wait_frdy(regs(base));
    }
    pub fn fifoRead(_: Hw, base: usize, dst: [*]u8, len: u16) void {
        fifo_read(regs(base), dst, len);
    }
    pub fn queueIn(_: Hw, speed: u8, pipe: u8, data: [*]const u8, len: u16) u16 {
        return ra8_usb_queue_in(speed, pipe, data, len);
    }
    pub const nullPtr = common.Log(tag).nullPtr;
};

pub fn setTarget(speed: u8, dev_addr: u8) u16 {
    return hb.setTarget(Hw{}, speed, dev_addr);
}

pub fn pipeSetup(speed: u8, pipe_num: u8, dev_addr: u8, ep_num: u8, device_to_host: bool, max_packet: u16) u16 {
    return hb.pipeSetup(Hw{}, speed, pipe_num, dev_addr, ep_num, device_to_host, max_packet);
}

pub fn bulkOut(speed: u8, pipe_num: u8, data: ?[*]const u8, len: u16) u16 {
    return hb.bulkOut(Hw{}, speed, pipe_num, data, len);
}

pub fn bulkIn(speed: u8, pipe_num: u8, buf: ?[*]u8, max_len: u16, out_received: ?*u16) u16 {
    return hb.bulkIn(Hw{}, speed, pipe_num, buf, max_len, out_received);
}

pub fn lineState(speed: u8) u16 {
    return hb.lineState(Hw{}, speed);
}
