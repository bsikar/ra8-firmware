//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_cgc_eswclk_init / ra8_cgc_eswclk_hz (RA8FW-584). The
//! HOCO-for-USB helper lives in cgc_usb.zig.

const common = @import("hal_common.zig");
const cgc_mod = @import("internal/cgc.zig");
const cgc_usb = @import("internal/cgc_usb.zig");
const eswclk = @import("internal/cgc_eswclk.zig");

const tag = "CGC";

const CgcOscsfRegs = struct {
    fn sysPtr(comptime T: type, off: usize) *volatile T {
        return @ptrFromInt(cgc_mod.system_base + off);
    }
    pub fn readSys8(_: @This(), off: usize) u8 {
        return sysPtr(u8, off).*;
    }
    pub fn evalSys8(_: @This(), off: usize, iter: u32, cond: bool) bool {
        return common.waitEval(sysPtr(u8, off), iter, cond);
    }
};

const HocoOps = struct {
    pub fn waitOscsfSet(_: HocoOps, bit: u8) u16 {
        return cgc_mod.waitOscsf(CgcOscsfRegs{}, bit, true);
    }
    pub fn info(_: HocoOps, msg: [:0]const u8) void {
        common.logInfo(tag, msg);
    }
    pub fn err(_: HocoOps, msg: [:0]const u8) void {
        common.logError(tag, msg);
    }
};

/// ESWCLK in Hz after the last successful init, 0 before.
var hz: u32 = 0;

/// R_SYSTEM byte and half-word registers by offset.
const Mmio = struct {
    pub fn read8(_: Mmio, off: usize) u8 {
        return @as(*volatile u8, @ptrFromInt(eswclk.system_base + off)).*;
    }
    pub fn write8(_: Mmio, off: usize, value: u8) void {
        @as(*volatile u8, @ptrFromInt(eswclk.system_base + off)).* = value;
    }
    pub fn write16(_: Mmio, off: usize, value: u16) void {
        @as(*volatile u16, @ptrFromInt(eswclk.system_base + off)).* = value;
    }
    pub fn eval(_: Mmio, off: usize, iter: u32, cond: bool) bool {
        const reg: *const volatile u8 = @ptrFromInt(eswclk.system_base + off);
        return common.waitEval(reg, iter, cond);
    }
};

const C = struct {
    pub fn hoco(_: C) u16 {
        return cgc_usb.ensureHocoRunning(Mmio{}, HocoOps{});
    }
    pub fn mstpEnable(_: C, id: u16) u16 {
        return common.ra8_mstp_enable(id);
    }
    pub fn info(_: C, msg: [:0]const u8) void {
        common.logInfo(tag, msg);
    }
    pub fn err(_: C, msg: [:0]const u8) void {
        common.logError(tag, msg);
    }
};

export fn ra8_cgc_eswclk_init() u16 {
    return eswclk.init(Mmio{}, C{}, &hz);
}

export fn ra8_cgc_eswclk_hz(out_hz: ?*u32) u16 {
    const out = out_hz orelse return common.k_ra8_err_null_ptr;
    out.* = hz;
    return common.k_ra8_ok;
}
