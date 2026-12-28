//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the internal voltage regulator (RA8FW-788), which replaces
//! ra8_vreg. Same 17 symbols, register write order, error codes and
//! log strings. Logic is in internal/vreg.zig.

const common = @import("hal_common.zig");
const v = @import("internal/vreg.zig");

const tag = "VREG";
const ok = v.ok;
const sysc_base: usize = 0x4001E000;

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

const EventFn = *const fn (?*anyopaque, u8) callconv(.c) void;

const hw = Mmio{};
pub const state_slot = common.SharedVar(v.State, "__ra8_hal_vreg_state", .{});
pub const handler_slot = common.SharedVar(?EventFn, "__ra8_hal_vreg_handler", null);
pub const handler_ctx_slot = common.SharedVar(?*anyopaque, "__ra8_hal_vreg_handler_ctx", null);

pub fn ra8_vreg_init(cfg_ptr: ?*const v.Cfg) u16 {
    const cfg = cfg_ptr orelse {
        common.logError(tag, "cfg must not be nullptr");
        return v.err_null_ptr;
    };
    if (v.validate(cfg)) |e| return e;
    hw.write(v.off_lvocr, 0);
    hw.write(v.off_vccsel, cfg.vccsel & v.vccsel_mask);
    if (cfg.mode == v.mode_dcdc) {
        state_slot.ptr().*.dcdcctl = v.enableDcdc(hw, cfg.fast_startup);
    } else {
        const ldo = v.packLdo(cfg);
        hw.write(v.off_dcdcctl, ldo);
        state_slot.ptr().*.dcdcctl = ldo;
    }
    const lvocr = v.lvocrOf(cfg.lv_profile);
    hw.write(v.off_lvocr, lvocr);
    state_slot.ptr().* = .{
        .dcdcctl = state_slot.ptr().*.dcdcctl,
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
    hw.write(v.off_dcdcctl, 0);
    hw.write(v.off_vccsel, 0);
    hw.write(v.off_lvocr, 0);
    state_slot.ptr().* = .{ .last_standby = state_slot.ptr().*.last_standby };
    return ok;
}

pub fn ra8_vreg_set_mode(mode: u8) u16 {
    if (mode != v.mode_ldo and mode != v.mode_dcdc) return v.err_invalid_arg;
    if (mode == v.mode_dcdc) {
        state_slot.ptr().*.dcdcctl = v.enableDcdc(hw, state_slot.ptr().*.fast_startup);
    } else {
        v.disableDcdc(hw, state_slot.ptr().*.ldo_boost);
        state_slot.ptr().*.dcdcctl = if (state_slot.ptr().*.ldo_boost) v.lcboost else 0;
    }
    return ok;
}

pub fn ra8_vreg_set_vccsel(sel: u8) u16 {
    if (sel > v.vccsel_max) return v.err_invalid_arg;
    hw.write(v.off_vccsel, sel & v.vccsel_mask);
    state_slot.ptr().*.vccsel = sel;
    return ok;
}

/// Read-modify-write one DCDCCTL bit and cache the result.
fn rmw(mask: u8, on: bool) void {
    const cur = v.setBit(hw.read(v.off_dcdcctl), mask, on);
    hw.write(v.off_dcdcctl, cur);
    state_slot.ptr().*.dcdcctl = cur;
}

pub fn ra8_vreg_set_ocp(level: u8) u16 {
    if (level > v.ocp_high) return v.err_invalid_arg;
    rmw(v.ocpen, level != v.ocp_off);
    state_slot.ptr().*.ocp = level;
    return ok;
}

pub fn ra8_vreg_set_fast_startup(enable: bool) u16 {
    rmw(v.fst, enable);
    state_slot.ptr().*.fast_startup = enable;
    return ok;
}

pub fn ra8_vreg_set_ldo_boost(enable: bool) u16 {
    rmw(v.lcboost, enable);
    state_slot.ptr().*.ldo_boost = enable;
    return ok;
}

pub fn ra8_vreg_set_lv_profile(profile: u8) u16 {
    if (profile > v.lv_p1) return v.err_invalid_arg;
    const bits = v.lvocrOf(profile);
    hw.write(v.off_lvocr, bits);
    state_slot.ptr().*.lvocr = bits;
    state_slot.ptr().*.lv_profile = profile;
    return ok;
}

pub fn ra8_vreg_get_status(out: ?*v.Status) u16 {
    const dst = out orelse {
        common.logError(tag, "out must not be nullptr");
        return v.err_null_ptr;
    };
    const dcdcctl = hw.read(v.off_dcdcctl);
    const vccsel = hw.read(v.off_vccsel);
    const lvocr = hw.read(v.off_lvocr);
    dst.* = v.decode(dcdcctl, vccsel, lvocr, state_slot.ptr().*.ocp);
    return ok;
}

pub fn ra8_vreg_clear_status(mask: u8) u16 {
    if (mask & ~v.dcdcctl_all != 0) return v.err_invalid_arg;
    const next = hw.read(v.off_dcdcctl) & ~mask;
    hw.write(v.off_dcdcctl, next);
    state_slot.ptr().*.dcdcctl = next;
    return ok;
}

pub fn ra8_vreg_reset() u16 {
    const err = ra8_vreg_deinit();
    state_slot.ptr().*.last_standby = v.standby_software;
    return err;
}

pub fn ra8_vreg_enter_standby(variant: u8) u16 {
    if (variant > v.standby_max) return v.err_invalid_arg;
    state_slot.ptr().*.last_standby = variant;
    v.disableDcdc(hw, false);
    return ok;
}

pub fn ra8_vreg_enter_stop() u16 {
    return ra8_vreg_enter_standby(v.standby_software);
}

pub fn ra8_vreg_exit_standby() u16 {
    if (!state_slot.ptr().*.initialized) return ok;
    hw.write(v.off_vccsel, state_slot.ptr().*.vccsel & v.vccsel_mask);
    hw.write(v.off_dcdcctl, state_slot.ptr().*.dcdcctl);
    hw.write(v.off_lvocr, state_slot.ptr().*.lvocr);
    return ok;
}

pub fn ra8_vreg_exit_stop() u16 {
    return ra8_vreg_exit_standby();
}

pub fn ra8_vreg_attach_handler(fn_ptr: ?EventFn, ctx: ?*anyopaque) u16 {
    handler_slot.ptr().* = fn_ptr;
    handler_ctx_slot.ptr().* = ctx;
    return ok;
}

pub fn ra8_vreg_dispatch() void {
    const f = handler_slot.ptr().* orelse return;
    f(handler_ctx_slot.ptr().*, hw.read(v.off_dcdcctl));
}
