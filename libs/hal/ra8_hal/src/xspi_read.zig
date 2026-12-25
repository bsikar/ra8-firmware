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
const hosted = builtin.os.tag != .freestanding;
const seam = struct {
    extern fn ra8_fake_mmio_poll(reg: *const volatile anyopaque, iter: u32, flag_set: bool) bool;
};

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
        return if (hosted) seam.ra8_fake_mmio_poll(self.ptr(cmd.off_ints), iter, cond) else cond;
    }
};

export fn ra8_xspi_flash_read(instance: u8, flash_addr: u32, buf: ?[*]u8, len: u32) u16 {
    const out = buf orelse {
        common.ra8_log_emit_error(tag, "buf must not be nullptr");
        return common.k_ra8_err_null_ptr;
    };
    if (len == 0 or len > rd.max_xfer) return common.k_ra8_err_invalid_arg;
    const base = ev.instanceBase(instance) orelse {
        common.ra8_log_emit_error(tag, "instance out of range");
        return common.k_ra8_err_null_ptr;
    };
    return rd.read(Regs{ .base = base }, flash_addr, out[0..len]);
}
