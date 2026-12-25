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
fn priv_ra8_cgc_wait_oscsf_set(bit: u8) u16 {
    return cgc_mod.waitOscsf(CgcOscsfRegs{}, bit, true);
}
fn priv_ra8_cgc_wait_oscsf_clear(bit: u8) u16 {
    return cgc_mod.waitOscsf(CgcOscsfRegs{}, bit, false);
}

var s_usb60ckcr_probe: u8 = 0;
var s_pll2_status_probe: u8 = 0;

const Mmio = struct {
    pub fn read8(_: Mmio, off: usize) u8 {
        return @as(*volatile u8, @ptrFromInt(cgc_usb.system_base + off)).*;
    }
    pub fn write8(_: Mmio, off: usize, val: u8) void {
        @as(*volatile u8, @ptrFromInt(cgc_usb.system_base + off)).* = val;
    }
    pub fn write16(_: Mmio, off: usize, val: u16) void {
        @as(*volatile u16, @ptrFromInt(cgc_usb.system_base + off)).* = val;
    }
    pub fn write32(_: Mmio, off: usize, val: u32) void {
        @as(*volatile u32, @ptrFromInt(cgc_usb.system_base + off)).* = val;
    }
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
        return priv_ra8_cgc_wait_oscsf_set(bit);
    }
    pub fn waitOscsfClear(_: Ops, bit: u8) u16 {
        return priv_ra8_cgc_wait_oscsf_clear(bit);
    }
    pub fn info(_: Ops, msg: [*:0]const u8) void {
        common.ra8_log_emit_info(tag, msg);
    }
    pub fn infoVal(_: Ops, msg: [*:0]const u8, val: u32) void {
        common.ra8_log_emit_info_val(tag, msg, val);
    }
    pub fn err(_: Ops, msg: [*:0]const u8) void {
        common.ra8_log_emit_error(tag, msg);
    }
    pub fn errVal(_: Ops, msg: [*:0]const u8, val: u32) void {
        common.ra8_log_emit_error_val(tag, msg, val);
    }
};

export fn ra8_cgc_pll2_enable(mul_int: u8, mul_quarters: u8, p_div_code: u8) u16 {
    return cgc_usb.pll2Enable(Mmio{}, Ops{}, mul_int, mul_quarters, p_div_code);
}

export fn ra8_cgc_usbfs_clock_enable() u16 {
    return cgc_usb.usbfsClockEnable(Mmio{}, Ops{});
}

export fn priv_ra8_cgc_ensure_hoco_running_for_usb_ck() u16 {
    return cgc_usb.ensureHocoRunning(Mmio{}, Ops{});
}

export fn ra8_cgc_usbhs_pll_enable() u16 {
    return cgc_usb.usbhsPllEnable(
        Mmio{},
        Ops{},
        @ptrCast(&s_usb60ckcr_probe),
        @ptrCast(&s_pll2_status_probe),
    );
}
