//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the internal voltage regulator (RA8FW-788), which replaces
//! ra8_vreg. Same 17 symbols, register write order, error codes and
//! log strings. Logic is in internal/vreg.zig.

const builtin = @import("builtin");
const common = @import("hal_common.zig");
const prcr = @import("internal/prcr.zig");
const v = @import("internal/vreg.zig");

const tag = "VREG";
const ok = v.ok;
const sysc_base: usize = 0x4001E000;
/// RA8D2/RA8P1 silicon does not implement legacy RA8M1/D1 SYSC.DCDCCTL (0x440)
/// or SYSC.VCCSEL (0x441) — DCDC vs Ext VDD is configured via OFS2.DCDCEN, and
/// only SYSC.LVOCR (0xAB0, PRCR.PRC1 protected) exists on chip (RA8FW-2454).
const has_legacy_dcdc_regs = builtin.os.tag != .freestanding;

fn writeLvocr(value: u8) void {
    const window = prcr.open(@ptrFromInt(prcr.addr), prcr.unlock_lpm);
    defer window.close();
    hw.write(v.off_lvocr, value);
}

const Mmio = struct {
    fn reg(off: u16) *volatile u8 {
        return @ptrFromInt(sysc_base + off);
    }
    pub fn read(_: Mmio, off: u16) u8 {
        return reg(off).*;
    }
    pub fn write(_: Mmio, off: u16, value: u8) void {
        reg(off).* = value;
    }
};

const EventFn = *const fn (?*anyopaque, u8) void;

const hw = Mmio{};
var state: v.State = .{};
var handler: ?EventFn = null;
var handler_ctx: ?*anyopaque = null;

pub fn ra8_vreg_init(cfg_ptr: ?*const v.Cfg) u16 {
    const cfg = cfg_ptr orelse {
        common.logError(tag, "cfg must not be nullptr");
        return v.err_null_ptr;
    };
    if (v.validate(cfg)) |e| return e;
    writeLvocr(0);
    if (comptime has_legacy_dcdc_regs) {
        hw.write(v.off_vccsel, cfg.vccsel & v.vccsel_mask);
        if (cfg.mode == v.mode_dcdc) {
            state.dcdcctl = v.enableDcdc(hw, cfg.fast_startup);
        } else {
            const ldo = v.packLdo(cfg);
            hw.write(v.off_dcdcctl, ldo);
            state.dcdcctl = ldo;
        }
    } else {
        state.dcdcctl = 0;
    }
    const lvocr = v.lvocrOf(cfg.lv_profile);
    writeLvocr(lvocr);
    state = .{
        .dcdcctl = state.dcdcctl,
        .vccsel = cfg.vccsel,
        .lvocr = lvocr,
        .ocp = cfg.ocp,
        .lv_profile = cfg.lv_profile,
        .last_standby = v.standby_software,
        .initialized = true,
        .fast_startup = cfg.fast_startup,
        .ldo_boost = cfg.ldo_boost,
    };
    common.logInfo(tag, "vreg_init");
    return ok;
}

pub fn ra8_vreg_deinit() u16 {
    if (comptime has_legacy_dcdc_regs) {
        hw.write(v.off_dcdcctl, 0);
        hw.write(v.off_vccsel, 0);
    }
    writeLvocr(0);
    state = .{ .last_standby = state.last_standby };
    return ok;
}

pub fn ra8_vreg_set_mode(mode: u8) u16 {
    if (mode != v.mode_ldo and mode != v.mode_dcdc) return v.err_invalid_arg;
    if (comptime !has_legacy_dcdc_regs) return common.err_not_supported;
    if (mode == v.mode_dcdc) {
        state.dcdcctl = v.enableDcdc(hw, state.fast_startup);
    } else {
        v.disableDcdc(hw, state.ldo_boost);
        state.dcdcctl = if (state.ldo_boost) v.lcboost else 0;
    }
    return ok;
}

pub fn ra8_vreg_set_vccsel(sel: u8) u16 {
    if (sel > v.vccsel_max) return v.err_invalid_arg;
    if (comptime !has_legacy_dcdc_regs) return common.err_not_supported;
    hw.write(v.off_vccsel, sel & v.vccsel_mask);
    state.vccsel = sel;
    return ok;
}

/// Read-modify-write one DCDCCTL bit and cache the result.
fn rmw(mask: u8, on: bool) void {
    const cur = v.setBit(hw.read(v.off_dcdcctl), mask, on);
    hw.write(v.off_dcdcctl, cur);
    state.dcdcctl = cur;
}

pub fn ra8_vreg_set_ocp(level: u8) u16 {
    if (level > v.ocp_high) return v.err_invalid_arg;
    if (comptime !has_legacy_dcdc_regs) return common.err_not_supported;
    rmw(v.ocpen, level != v.ocp_off);
    state.ocp = level;
    return ok;
}

pub fn ra8_vreg_set_fast_startup(enable: bool) u16 {
    if (comptime !has_legacy_dcdc_regs) return common.err_not_supported;
    rmw(v.fst, enable);
    state.fast_startup = enable;
    return ok;
}

pub fn ra8_vreg_set_ldo_boost(enable: bool) u16 {
    if (comptime !has_legacy_dcdc_regs) return common.err_not_supported;
    rmw(v.lcboost, enable);
    state.ldo_boost = enable;
    return ok;
}

pub fn ra8_vreg_set_lv_profile(profile: u8) u16 {
    if (profile > v.lv_p1) return v.err_invalid_arg;
    const bits = v.lvocrOf(profile);
    writeLvocr(bits);
    state.lvocr = bits;
    state.lv_profile = profile;
    return ok;
}

pub fn ra8_vreg_get_status(out: ?*v.Status) u16 {
    const dst = out orelse {
        common.logError(tag, "out must not be nullptr");
        return v.err_null_ptr;
    };
    const dcdcctl: u8 = if (comptime has_legacy_dcdc_regs) hw.read(v.off_dcdcctl) else 0;
    const vccsel: u8 = if (comptime has_legacy_dcdc_regs) hw.read(v.off_vccsel) else 0;
    const lvocr = hw.read(v.off_lvocr);
    dst.* = v.decode(dcdcctl, vccsel, lvocr, state.ocp);
    return ok;
}

pub fn ra8_vreg_clear_status(mask: u8) u16 {
    if (mask & ~v.dcdcctl_all != 0) return v.err_invalid_arg;
    if (comptime !has_legacy_dcdc_regs) return common.err_not_supported;
    const next = hw.read(v.off_dcdcctl) & ~mask;
    hw.write(v.off_dcdcctl, next);
    state.dcdcctl = next;
    return ok;
}

pub fn ra8_vreg_reset() u16 {
    const err = ra8_vreg_deinit();
    state.last_standby = v.standby_software;
    return err;
}

pub fn ra8_vreg_enter_standby(variant: u8) u16 {
    if (variant > v.standby_max) return v.err_invalid_arg;
    state.last_standby = variant;
    if (comptime has_legacy_dcdc_regs) {
        v.disableDcdc(hw, false);
    }
    return ok;
}

pub fn ra8_vreg_enter_stop() u16 {
    return ra8_vreg_enter_standby(v.standby_software);
}

pub fn ra8_vreg_exit_standby() u16 {
    if (!state.initialized) return ok;
    if (comptime has_legacy_dcdc_regs) {
        hw.write(v.off_vccsel, state.vccsel & v.vccsel_mask);
        hw.write(v.off_dcdcctl, state.dcdcctl);
    }
    writeLvocr(state.lvocr);
    return ok;
}

pub fn ra8_vreg_exit_stop() u16 {
    return ra8_vreg_exit_standby();
}

pub fn ra8_vreg_attach_handler(fn_ptr: ?EventFn, ctx: ?*anyopaque) u16 {
    handler = fn_ptr;
    handler_ctx = ctx;
    return ok;
}

pub fn ra8_vreg_dispatch() void {
    const f = handler orelse return;
    const flags: u8 = if (comptime has_legacy_dcdc_regs) hw.read(v.off_dcdcctl) else hw.read(v.off_lvocr);
    f(handler_ctx, flags);
}
