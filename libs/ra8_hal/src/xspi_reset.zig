//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for XSPI suspend, resume and software reset (RA8FW-867). The
//! manual-command helpers are Zig exports in xspi_cmd.zig.

const common = @import("hal_common.zig");
const ev = @import("internal/xspi_events.zig");
const rst = @import("internal/xspi_reset.zig");

const tag = "XSPI";

const xspi_cmd_mod = @import("internal/xspi_cmd.zig");
const xspi_poll_seam = struct {
    extern fn ra8_fake_mmio_poll(reg: *const volatile anyopaque, iter: u32, flag_set: bool) bool;
};
const XspiCmdRegs = struct {
    base: usize,
    fn ptr(self: @This(), off: usize) *volatile u32 {
        return @ptrFromInt(self.base + off);
    }
    pub fn read(self: @This(), off: usize) u32 {
        return self.ptr(off).*;
    }
    pub fn write(self: @This(), off: usize, v: u32) void {
        self.ptr(off).* = v;
    }
    pub fn poll(self: @This(), iter: u32, cond: bool) bool {
        return if (common.hosted) xspi_poll_seam.ra8_fake_mmio_poll(self.ptr(xspi_cmd_mod.off_ints), iter, cond) else cond;
    }
};
fn priv_ra8_xspi_kick_command(reg: *volatile anyopaque) u16 {
    return xspi_cmd_mod.kick(XspiCmdRegs{ .base = @intFromPtr(reg) });
}
fn priv_ra8_xspi_issue_simple_opcode(reg: *volatile anyopaque, opcode: u8) u16 {
    return xspi_cmd_mod.issue(XspiCmdRegs{ .base = @intFromPtr(reg) }, opcode, 0);
}

const Ops = struct {
    base: usize,

    pub fn write(self: Ops, off: usize, v: u32) void {
        @as(*volatile u32, @ptrFromInt(self.base + off)).* = v;
    }
    pub fn kick(self: Ops) u16 {
        return priv_ra8_xspi_kick_command(@ptrFromInt(self.base));
    }
};

fn badInstance() u16 {
    common.ra8_log_emit_error(tag, "instance out of range");
    return common.k_ra8_err_null_ptr;
}

fn simple(instance: u8, opcode: u8) u16 {
    const b = ev.instanceBase(instance) orelse return badInstance();
    return priv_ra8_xspi_issue_simple_opcode(@ptrFromInt(b), opcode);
}

export fn ra8_xspi_suspend(instance: u8) u16 {
    return simple(instance, rst.op_suspend);
}

export fn ra8_xspi_resume(instance: u8) u16 {
    return simple(instance, rst.op_resume);
}

export fn ra8_xspi_software_reset(instance: u8, cmd_bytes: u8) u16 {
    const b = ev.instanceBase(instance) orelse return badInstance();
    return rst.reset(Ops{ .base = b }, cmd_bytes) catch common.k_ra8_err_invalid_arg;
}
