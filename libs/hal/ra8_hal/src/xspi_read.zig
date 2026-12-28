//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the XSPI flash read path (RA8FW-870). Logic lives in
//! internal/xspi_read.zig. Program and erase reuse rangeCheck and
//! chunkHeader from Zig (xspi_program.zig, RA8FW-871).

const builtin = @import("builtin");
const common = @import("hal_common.zig");
const cmd = @import("internal/xspi_cmd.zig");
const ev = @import("internal/xspi_events.zig");
const rd = @import("internal/xspi_read.zig");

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

export fn ra8_xspi_flash_read(instance: u8, flash_addr: u32, buf: ?[*]u8, len: u32) u16 {
    const out = buf orelse {
        common.logError(tag, "buf must not be nullptr");
        return common.k_ra8_err_null_ptr;
    };
    if (len == 0 or len > rd.max_xfer) return common.k_ra8_err_invalid_arg;
    const base = ev.instanceBase(instance) orelse {
        common.logError(tag, "instance out of range");
        return common.k_ra8_err_null_ptr;
    };
    return rd.read(Regs{ .base = base }, flash_addr, out[0..len]);
}
