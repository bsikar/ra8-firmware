//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for shared USB register/FIFO helpers (was ra8_usb.c).

const common = @import("abi_common.zig");
const options = @import("ra8_hal_options");
const alias = @import("internal/periph_alias.zig");
const core = @import("internal/usb_core.zig");

const tag = "USB";
const fs_base: usize = alias.of(core.usb_fs_base, options.periph_ns_alias);
const hs_base: usize = alias.of(core.usb_hs_base, options.periph_ns_alias);

const Mmio = struct {
    base: usize,

    pub fn read8(self: Mmio, off: usize) u8 {
        return @as(*volatile u8, @ptrFromInt(self.base + off)).*;
    }
    pub fn write8(self: Mmio, off: usize, val: u8) void {
        @as(*volatile u8, @ptrFromInt(self.base + off)).* = val;
    }
    pub fn read16(self: Mmio, off: usize) u16 {
        return @as(*volatile u16, @ptrFromInt(self.base + off)).*;
    }
    pub fn write16(self: Mmio, off: usize, val: u16) void {
        @as(*volatile u16, @ptrFromInt(self.base + off)).* = val;
    }
    pub fn read32(self: Mmio, off: usize) u32 {
        return @as(*volatile u32, @ptrFromInt(self.base + off)).*;
    }
    pub fn write32(self: Mmio, off: usize, val: u32) void {
        @as(*volatile u32, @ptrFromInt(self.base + off)).* = val;
    }
    pub fn rmw16(self: Mmio, off: usize, set_mask: u16, clr_mask: u16) void {
        const ptr: *volatile u16 = @ptrFromInt(self.base + off);
        ptr.* = (ptr.* & ~clr_mask) | set_mask;
    }
    pub fn evalFrdy(self: Mmio, iter: u32, cond: bool) bool {
        const ptr: *const volatile u16 = @ptrFromInt(self.base + core.off_cfifoctr);
        return common.waitEval(ptr, iter, cond);
    }
};

const Ops = struct {
    pub fn errVal(_: Ops, msg: [*:0]const u8, val: u32) void {
        common.ra8_log_emit_error_val(tag, msg, val);
    }
};

export fn priv_pick(speed: u8) ?*volatile anyopaque {
    if (speed == core.speed_fs) return @ptrFromInt(fs_base);
    if (speed == core.speed_hs) return @ptrFromInt(hs_base);
    return null;
}

export fn priv_mstp(speed: u8) u16 {
    return core.mstpId(speed);
}

export fn priv_rmw16(reg: *volatile u16, set_mask: u16, clr_mask: u16) void {
    reg.* = (reg.* & ~clr_mask) | set_mask;
}

export fn priv_is_hs(reg: ?*const volatile anyopaque) bool {
    const ptr = reg orelse return false;
    return @intFromPtr(ptr) == hs_base;
}

export fn priv_select_cfifo(reg: *volatile anyopaque, pipe_num: u16, is_in_dir: bool) void {
    const base = @intFromPtr(reg);
    core.selectCfifo(Mmio{ .base = base }, base == hs_base, pipe_num, is_in_dir);
}

export fn priv_wait_frdy(reg: *volatile anyopaque) u16 {
    return core.waitFrdy(Mmio{ .base = @intFromPtr(reg) });
}

export fn priv_dcp_pid(reg: *volatile anyopaque, pid: u16) void {
    Mmio.rmw16(.{ .base = @intFromPtr(reg) }, core.off_dcpctr, pid, core.pid_mask);
}

export fn priv_pipe_pid(reg: *volatile anyopaque, pipe_num: u8, pid: u16) void {
    const idx = @as(usize, pipe_num - 1) * 2;
    Mmio.rmw16(.{ .base = @intFromPtr(reg) }, core.off_pipectr + idx, pid, core.pid_mask);
}

export fn priv_pipebuf_word(pipe_num: u8, max_packet: u16) u16 {
    return core.pipebufWord(pipe_num, max_packet);
}

export fn priv_pipecfg_word(ep_addr: u8, dir: u8, ep_type: u8, dblb_in: bool) u16 {
    return core.pipecfgWord(ep_addr, dir, ep_type, dblb_in);
}

export fn priv_pipe_quiesce(reg: *volatile anyopaque, pipe_num: u8) void {
    core.pipeQuiesce(Mmio{ .base = @intFromPtr(reg) }, pipe_num);
}

export fn priv_fifo_write(reg: *volatile anyopaque, data: ?[*]const u8, len: u16) void {
    const base = @intFromPtr(reg);
    core.fifoWrite(Mmio{ .base = base }, base == hs_base, data, len);
}

export fn priv_fifo_read(reg: *volatile anyopaque, data: [*]u8, len: u16) void {
    const base = @intFromPtr(reg);
    core.fifoRead(Mmio{ .base = base }, base == hs_base, data, len);
}

export fn priv_dcp_push_chunk(reg: *volatile anyopaque, p: ?[*]const u8, n: u16) u16 {
    const base = @intFromPtr(reg);
    return core.dcpPushChunk(Mmio{ .base = base }, Ops{}, base == hs_base, p, n);
}
