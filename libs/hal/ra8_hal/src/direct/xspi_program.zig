//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for XSPI flash page program and sector erase (RA8FW-871).
//! Logic lives in internal/xspi_program.zig. ra8_xspi_flash is gone.

const builtin = @import("builtin");
const common = @import("../hal_common.zig");
const cmd = @import("../internal/xspi_cmd.zig");
const ev = @import("../internal/xspi_events.zig");
const pg = @import("../internal/xspi_program.zig");
const rd = @import("../internal/xspi_read.zig");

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
    pub fn delayUs(_: Regs, usec: u32) void {
        if (comptime !common.on_arm_target) return;
        var u: u32 = 0;
        while (u < usec) : (u += 1) {
            var i: u32 = 0;
            while (i < pg.nop_loops_per_us) : (i += 1) asm volatile ("nop");
        }
    }
};

fn instanceRegs(instance: u8) ?Regs {
    const base = ev.instanceBase(instance) orelse {
        common.logError(tag, "instance out of range");
        return null;
    };
    return Regs{ .base = base };
}

pub fn ra8_xspi_flash_program(instance: u8, flash_addr: u32, data: ?[*]const u8, len: u32) u16 {
    const src = data orelse {
        common.logError(tag, "data must not be nullptr");
        return common.err_null_ptr;
    };
    if (len == 0 or len > rd.max_xfer) return common.err_invalid_arg;
    const regs = instanceRegs(instance) orelse return common.err_null_ptr;
    return pg.program(regs, flash_addr, src[0..len]);
}

pub fn ra8_xspi_flash_erase_sector(instance: u8, flash_addr: u32) u16 {
    const regs = instanceRegs(instance) orelse return common.err_null_ptr;
    return pg.eraseSector(regs, flash_addr);
}
