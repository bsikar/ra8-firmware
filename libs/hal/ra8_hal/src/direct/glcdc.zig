//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for GLCDC.
//! Layer/blend/CLUT exports live in `glcdc_layer.zig`, gamma in
//! `glcdc_gamma.zig`, and `ra8_glcdc_exit_stop` in `exit_stop.zig`.

const common = @import("../hal_common.zig");
const glcdc = @import("../internal/glcdc.zig");

const tag: [:0]const u8 = "GLCDC";

pub const state_slot = common.SharedVar(glcdc.State, "__ra8_hal_direct_glcdc_state", .{});

const Hw = struct {
    pub const read32 = common.FixedMmio(glcdc.base).read32;
    pub const write32 = common.FixedMmio(glcdc.base).write32;
    pub fn syscRead8(_: Hw, addr: usize) u8 {
        return @as(*const volatile u8, @ptrFromInt(addr)).*;
    }
    pub fn syscWrite8(_: Hw, addr: usize, val: u8) void {
        @as(*volatile u8, @ptrFromInt(addr)).* = val;
    }
    pub fn syscWrite16(_: Hw, addr: usize, val: u16) void {
        @as(*volatile u16, @ptrFromInt(addr)).* = val;
    }
    pub fn poll8(_: Hw, addr: usize, iter: u32, cond: bool) bool {
        return common.waitEval(@ptrFromInt(addr), iter, cond);
    }
    pub const mstpEnable = common.Log(tag).mstpEnable;
    pub const mstpDisable = common.Log(tag).mstpDisable;
    pub const logInfoVal = common.Log(tag).logInfoVal;
    pub fn logErr(_: Hw, msg: [:0]const u8) void {
        common.logError(tag, msg);
    }
    pub fn logErrVal(_: Hw, msg: [:0]const u8, val: u16) void {
        common.logErrorVal(tag, msg, val);
    }
};

pub fn ra8_glcdc_init(cfg: ?*const glcdc.Config) u16 {
    return glcdc.init(Hw{}, cfg);
}

pub fn ra8_glcdc_start(enable: bool) u16 {
    return glcdc.start(Hw{}, enable);
}

pub fn ra8_glcdc_set_dithering(mode: u8) u16 {
    return glcdc.setDithering(Hw{}, mode);
}

pub fn ra8_glcdc_set_brightness(r: u8, g: u8, b: u8) u16 {
    return glcdc.setBrightness(Hw{}, r, g, b);
}

pub fn ra8_glcdc_set_contrast(r: u8, g: u8, b: u8) u16 {
    return glcdc.setContrast(Hw{}, r, g, b);
}

pub fn ra8_glcdc_deinit() u16 {
    return glcdc.deinit(Hw{}, &state_slot.ptr().*);
}

pub fn ra8_glcdc_get_status(out_mask: ?*u32) u16 {
    const out = out_mask orelse {
        common.logError(tag, "out_mask must not be nullptr");
        return common.err_null_ptr;
    };
    out.* = Hw.read32(Hw{}, glcdc.off_sys_stat);
    return common.ok;
}

pub fn ra8_glcdc_clear_status(mask: u32) u16 {
    const cur = Hw.read32(Hw{}, glcdc.off_sys_stat);
    Hw.write32(Hw{}, glcdc.off_sys_stat, cur & ~mask);
    return common.ok;
}

pub fn ra8_glcdc_attach_handler(fn_cb: ?glcdc.EventFn, ctx: ?*anyopaque) u16 {
    state_slot.ptr().*.fn_cb = fn_cb;
    state_slot.ptr().*.ctx = ctx;
    return common.ok;
}

pub fn ra8_glcdc_dispatch() void {
    glcdc.dispatch(Hw{}, &state_slot.ptr().*);
}

pub fn ra8_glcdc_enter_stop() u16 {
    Hw.write32(Hw{}, glcdc.off_sys_cfg, 0);
    return common.ra8_mstp_disable(glcdc.mstp_glcdc);
}
