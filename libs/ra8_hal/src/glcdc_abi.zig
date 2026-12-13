//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI exports for GLCDC (`inc/ra8_glcdc.h`), replacing `ra8_glcdc.c`.
//! Layer/blend/CLUT exports live in `glcdc_layer_abi.zig`, gamma in
//! `glcdc_gamma_abi.zig`, and `ra8_glcdc_exit_stop` in `exit_stop_abi.zig`.

const common = @import("abi_common.zig");
const glcdc = @import("internal/glcdc.zig");

const tag: [*:0]const u8 = "GLCDC";

extern fn ra8_mstp_enable(id: u16) u16;
extern fn ra8_mstp_disable(id: u16) u16;

var s_state: glcdc.State = .{};

const Hw = struct {
    fn reg32(off: usize) *volatile u32 {
        return @ptrFromInt(glcdc.base + off);
    }
    pub fn read32(_: Hw, off: usize) u32 {
        return reg32(off).*;
    }
    pub fn write32(_: Hw, off: usize, val: u32) void {
        reg32(off).* = val;
    }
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
    pub fn mstpEnable(_: Hw, id: u16) u16 {
        return ra8_mstp_enable(id);
    }
    pub fn mstpDisable(_: Hw, id: u16) u16 {
        return ra8_mstp_disable(id);
    }
    pub fn logInfoVal(_: Hw, msg: [*:0]const u8, val: u32) void {
        common.ra8_log_emit_info_val(tag, msg, val);
    }
    pub fn logErr(_: Hw, msg: [*:0]const u8) void {
        common.ra8_log_emit_error(tag, msg);
    }
    pub fn logErrVal(_: Hw, msg: [*:0]const u8, val: u16) void {
        common.ra8_log_emit_error_val(tag, msg, val);
    }
};

export fn ra8_glcdc_init(cfg: ?*const glcdc.Config) u16 {
    return glcdc.init(Hw{}, cfg);
}

export fn ra8_glcdc_start(enable: bool) u16 {
    return glcdc.start(Hw{}, enable);
}

export fn ra8_glcdc_set_dithering(mode: u8) u16 {
    return glcdc.setDithering(Hw{}, mode);
}

export fn ra8_glcdc_set_brightness(r: u8, g: u8, b: u8) u16 {
    return glcdc.setBrightness(Hw{}, r, g, b);
}

export fn ra8_glcdc_set_contrast(r: u8, g: u8, b: u8) u16 {
    return glcdc.setContrast(Hw{}, r, g, b);
}

export fn ra8_glcdc_deinit() u16 {
    return glcdc.deinit(Hw{}, &s_state);
}

export fn ra8_glcdc_get_status(out_mask: ?*u32) u16 {
    const out = out_mask orelse {
        common.ra8_log_emit_error(tag, "out_mask must not be nullptr");
        return common.k_ra8_err_null_ptr;
    };
    out.* = Hw.read32(Hw{}, glcdc.off_sys_stat);
    return common.k_ra8_ok;
}

export fn ra8_glcdc_clear_status(mask: u32) u16 {
    const cur = Hw.read32(Hw{}, glcdc.off_sys_stat);
    Hw.write32(Hw{}, glcdc.off_sys_stat, cur & ~mask);
    return common.k_ra8_ok;
}

export fn ra8_glcdc_attach_handler(fn_cb: ?glcdc.EventFn, ctx: ?*anyopaque) u16 {
    s_state.fn_cb = fn_cb;
    s_state.ctx = ctx;
    return common.k_ra8_ok;
}

export fn ra8_glcdc_dispatch() void {
    glcdc.dispatch(Hw{}, &s_state);
}

export fn ra8_glcdc_enter_stop() u16 {
    Hw.write32(Hw{}, glcdc.off_sys_cfg, 0);
    return ra8_mstp_disable(glcdc.mstp_glcdc);
}
