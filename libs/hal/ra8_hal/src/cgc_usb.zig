//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_cgc_usb (PLL2, USBCKCR, USB60CKCR, HOCO helper).

const common = @import("hal_common.zig");
const options = @import("ra8_hal_options");
const alias = @import("internal/periph_alias.zig");
const cgc_usb = @import("internal/cgc_usb.zig");

const tag = "CGC";
const mstp_base: usize = alias.of(0x4020_3000, options.periph_ns_alias);
const off_mstpcrb: usize = 0x04;

const cgc_mod = @import("internal/cgc.zig");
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
fn cgc_wait_oscsf_set(bit: u8) u16 {
    return cgc_mod.waitOscsf(CgcOscsfRegs{}, bit, true);
}
fn cgc_wait_oscsf_clear(bit: u8) u16 {
    return cgc_mod.waitOscsf(CgcOscsfRegs{}, bit, false);
}

pub const usb60ckcr_probe_slot = common.SharedVar(u8, "__ra8_hal_cgc_usb_usb60ckcr_probe", 0);
pub const pll2_status_probe_slot = common.SharedVar(u8, "__ra8_hal_cgc_usb_pll2_status_probe", 0);

const Mmio = struct {
    pub const read8 = common.FixedMmio(cgc_usb.system_base).read8;
    pub const write8 = common.FixedMmio(cgc_usb.system_base).write8;
    pub const write16 = common.FixedMmio(cgc_usb.system_base).write16;
    pub const write32 = common.FixedMmio(cgc_usb.system_base).write32;
    pub fn eval8(_: Mmio, off: usize, iter: u32, cond: bool) bool {
        const reg: *const volatile u8 = @ptrFromInt(cgc_usb.system_base + off);
        return common.waitEval(reg, iter, cond);
    }
    pub fn setMstpStop(_: Mmio, mask: u32) void {
        const mstpb: *volatile u32 = @ptrFromInt(mstp_base + off_mstpcrb);
        mstpb.* = mstpb.* | mask;
        _ = mstpb.*;
    }
};

const Ops = struct {
    pub fn waitOscsfSet(_: Ops, bit: u8) u16 {
        return cgc_wait_oscsf_set(bit);
    }
    pub fn waitOscsfClear(_: Ops, bit: u8) u16 {
        return cgc_wait_oscsf_clear(bit);
    }
    pub const info = common.Log(tag).info;
    pub const infoVal = common.Log(tag).infoVal;
    pub const err = common.Log(tag).err;
    pub const errVal = common.Log(tag).errVal;
};

pub fn ra8_cgc_pll2_enable(mul_int: u8, mul_quarters: u8, p_div_code: u8) u16 {
    return cgc_usb.pll2Enable(Mmio{}, Ops{}, mul_int, mul_quarters, p_div_code);
}

pub fn ra8_cgc_usbfs_clock_enable() u16 {
    return cgc_usb.usbfsClockEnable(Mmio{}, Ops{});
}

pub fn ra8_cgc_usbhs_pll_enable() u16 {
    return cgc_usb.usbhsPllEnable(
        Mmio{},
        Ops{},
        @ptrCast(&usb60ckcr_probe_slot.ptr().*),
        @ptrCast(&pll2_status_probe_slot.ptr().*),
    );
}
