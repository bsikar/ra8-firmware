//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the XSPI manual-command core, ra8_xspi_flash_read_status and
//! ra8_xspi_flash_read_id (RA8FW-869). Logic lives in internal/xspi_cmd.zig.
//! The priv_ exports keep their C names and prototypes in
//! ra8_xspi_internal.h; xspi_reset.zig calls them through C externs.

const builtin = @import("builtin");
const common = @import("hal_common.zig");
const cmd = @import("internal/xspi_cmd.zig");
const ev = @import("internal/xspi_events.zig");

const tag = "XSPI";
const Regs = struct {
    base: usize,

    fn ptr(self: Regs, off: usize) *volatile u32 {
        return @ptrFromInt(self.base + off);
    }
    pub fn read(self: Regs, off: usize) u32 {
        return self.ptr(off).*;
    }
    pub fn write(self: Regs, off: usize, v: u32) void {
        self.ptr(off).* = v;
    }
    pub fn poll(self: Regs, iter: u32, cond: bool) bool {
        return common.mmioPoll(self.ptr(cmd.off_ints), iter, cond);
    }
};

fn regsOf(reg: *volatile anyopaque) Regs {
    return .{ .base = @intFromPtr(reg) };
}

fn instanceRegs(instance: u8) ?Regs {
    const b = ev.instanceBase(instance) orelse {
        common.logError(tag, "instance out of range");
        return null;
    };
    return .{ .base = b };
}

export fn ra8_xspi_flash_read_status(instance: u8, out_status: ?*u8) u16 {
    const out = out_status orelse {
        common.logError(tag, "out_status must not be nullptr");
        return common.k_ra8_err_null_ptr;
    };
    const regs = instanceRegs(instance) orelse return common.k_ra8_err_null_ptr;
    return cmd.readStatus(regs, out);
}

export fn ra8_xspi_flash_read_id(instance: u8, out_id: ?*u32) u16 {
    const out = out_id orelse {
        common.logError(tag, "out_id must not be nullptr");
        return common.k_ra8_err_null_ptr;
    };
    const regs = instanceRegs(instance) orelse return common.k_ra8_err_null_ptr;
    return cmd.readId(regs, out);
}
