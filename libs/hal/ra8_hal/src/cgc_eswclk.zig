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
    pub const info = common.Log(tag).info;
    pub const err = common.Log(tag).err;
};

/// ESWCLK in Hz after the last successful init, 0 before.
pub const hz_slot = common.SharedVar(u32, "__ra8_hal_cgc_eswclk_hz", 0);

/// R_SYSTEM byte and half-word registers by offset.
const Mmio = struct {
    pub const read8 = common.FixedMmio(eswclk.system_base).read8;
    pub const write8 = common.FixedMmio(eswclk.system_base).write8;
    pub const write16 = common.FixedMmio(eswclk.system_base).write16;
    pub fn eval(_: Mmio, off: usize, iter: u32, cond: bool) bool {
        const reg: *const volatile u8 = @ptrFromInt(eswclk.system_base + off);
        return common.waitEval(reg, iter, cond);
    }
};

const C = struct {
    pub fn hoco(_: C) u16 {
        return cgc_usb.ensureHocoRunning(Mmio{}, HocoOps{});
    }
    pub const mstpEnable = common.Log(tag).mstpEnable;
    pub const info = common.Log(tag).info;
    pub const err = common.Log(tag).err;
};

pub fn ra8_cgc_eswclk_init() u16 {
    return eswclk.init(Mmio{}, C{}, &hz_slot.ptr().*);
}

pub fn ra8_cgc_eswclk_hz(out_hz: ?*u32) u16 {
    const out = out_hz orelse return common.err_null_ptr;
    out.* = hz_slot.ptr().*;
    return common.ok;
}
