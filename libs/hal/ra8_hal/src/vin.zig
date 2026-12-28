//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for VIN CSI-2 video input capture, CSC, UDS scaling, LUT, and IRQ
//! dispatch.

const common = @import("hal_common.zig");
const vin = @import("internal/vin.zig");

const tag = "VIN";
pub const state_slot = common.SharedVar(vin.State, "__ra8_hal_vin_state", .{});

const Hw = struct {
    pub const read32 = common.FixedMmio(vin.base_addr).read32;
    pub const write32 = common.FixedMmio(vin.base_addr).write32;
    pub fn waitEval(_: Hw, off: usize, iter: u32, cond: bool) bool {
        return common.waitEval(@as(*const volatile anyopaque, @ptrFromInt(vin.base_addr + off)), iter, cond);
    }
    pub const mstpEnable = common.Log(tag).mstpEnable;
    pub const mstpDisable = common.Log(tag).mstpDisable;
    pub const err = common.Log(tag).err;
    pub const errVal = common.Log(tag).errVal;
    pub const info = common.Log(tag).info;
    pub const infoVal = common.Log(tag).infoVal;
};

pub fn ra8_vin_init(cfg: ?*const vin.Config) u16 {
    return vin.init(Hw{}, cfg);
}

pub fn ra8_vin_deinit() u16 {
    return vin.deinit(Hw{}, &state_slot.ptr().*);
}

pub fn ra8_vin_reset() u16 {
    return vin.reset(Hw{});
}

pub fn ra8_vin_capture_arm(mode: u8) u16 {
    return vin.captureArm(Hw{}, mode);
}

pub fn ra8_vin_capture_disarm() u16 {
    return vin.captureDisarm(Hw{});
}

pub fn ra8_vin_set_preclip(window: ?*const vin.Preclip) u16 {
    return vin.setPreclip(Hw{}, window);
}

pub fn ra8_vin_set_uds_scale(scale: ?*const vin.UdsScale) u16 {
    return vin.setUdsScale(Hw{}, scale);
}

pub fn ra8_vin_set_uds_passband(v_bwidth: u8, h_bwidth: u8) u16 {
    return vin.setUdsPassband(Hw{}, v_bwidth, h_bwidth);
}

pub fn ra8_vin_set_uds_clip(v_size: u16, h_size: u16) u16 {
    return vin.setUdsClip(Hw{}, v_size, h_size);
}

pub fn ra8_vin_set_uds_ctrl(ctrl: ?*const vin.UdsCtrl) u16 {
    return vin.setUdsCtrl(Hw{}, ctrl);
}

pub fn ra8_vin_enable_scaling(enable: bool) u16 {
    Hw.write32(Hw{}, vin.off_mc, (Hw.read32(Hw{}, vin.off_mc) & ~vin.mc_scle) | (if (enable) vin.mc_scle else 0));
    return vin.ok;
}

pub fn ra8_vin_lut_program(y_table: ?[*]const u8, cb_table: ?[*]const u8, cr_table: ?[*]const u8, enable: bool) u16 {
    return vin.lutProgram(Hw{}, y_table, cb_table, cr_table, enable);
}

pub fn ra8_vin_set_yc_to_rgb(coeffs: ?*const vin.YcToRgb) u16 {
    return vin.setYcToRgb(Hw{}, coeffs);
}

pub fn ra8_vin_set_rgb_to_yc(channel: u8, row: ?*const vin.RgbToYcChan) u16 {
    return vin.setRgbToYc(Hw{}, channel, row);
}

pub fn ra8_vin_set_dithering(mode: u8, direction: bool) u16 {
    return vin.setDithering(Hw{}, mode, direction);
}

pub fn ra8_vin_set_yuv444_mode(mode: u8) u16 {
    return vin.setYuv444Mode(Hw{}, mode);
}

pub fn ra8_vin_set_interlace_mode(mode: u8) u16 {
    return vin.setInterlaceMode(Hw{}, mode);
}

pub fn ra8_vin_set_data_mode(mode: ?*const vin.DataMode) u16 {
    return vin.setDataMode(Hw{}, mode);
}

pub fn ra8_vin_set_csi_input(input: ?*const vin.CsiInput) u16 {
    return vin.setCsiInput(Hw{}, input);
}

pub fn ra8_vin_set_field_detect(detect: ?*const vin.FieldDetect) u16 {
    return vin.setFieldDetect(Hw{}, detect);
}

pub fn ra8_vin_set_framebuffers(mb1: u32, mb2: u32, mb3: u32) u16 {
    return vin.setFramebuffers(Hw{}, mb1, mb2, mb3);
}

pub fn ra8_vin_set_uv_offset(uv_addr: u32) u16 {
    if ((uv_addr & vin.mb_align_mask) != 0) return vin.invalid_arg;
    Hw.write32(Hw{}, vin.off_uvaof, uv_addr);
    return vin.ok;
}

pub fn ra8_vin_get_status(out_mask: ?*u32) u16 {
    const out = out_mask orelse {
        Hw.err(Hw{}, "out_mask must not be nullptr");
        return vin.null_ptr;
    };
    out.* = Hw.read32(Hw{}, vin.off_ints);
    return vin.ok;
}

pub fn ra8_vin_clear_status(mask: u32) u16 {
    Hw.write32(Hw{}, vin.off_ints, mask & vin.int_w1c_mask);
    return vin.ok;
}

pub fn ra8_vin_get_module_status(out_status: ?*vin.ModuleStatus) u16 {
    return vin.getModuleStatus(Hw{}, out_status);
}

pub fn ra8_vin_get_line_count(out_count: ?*u16) u16 {
    const out = out_count orelse {
        Hw.err(Hw{}, "out_count must not be nullptr");
        return vin.null_ptr;
    };
    out.* = @truncate(Hw.read32(Hw{}, vin.off_lc) & 0xFFF);
    return vin.ok;
}

pub fn ra8_vin_get_active_buffer(out_id: ?*u8) u16 {
    const out = out_id orelse {
        Hw.err(Hw{}, "out_id must not be nullptr");
        return vin.null_ptr;
    };
    out.* = @truncate((Hw.read32(Hw{}, vin.off_ms) >> 3) & 3);
    return vin.ok;
}

pub fn ra8_vin_set_interrupt_enable(mask: u32) u16 {
    Hw.write32(Hw{}, vin.off_ie, mask);
    return vin.ok;
}

pub fn ra8_vin_set_scanline_compare(line: u16) u16 {
    if (line > 0xFFF) return vin.invalid_arg;
    Hw.write32(Hw{}, vin.off_si, line);
    return vin.ok;
}

pub fn ra8_vin_attach_handler(func: ?vin.EventFn, ctx: ?*anyopaque) u16 {
    state_slot.ptr().*.ev_fn = func;
    state_slot.ptr().*.ev_ctx = ctx;
    return vin.ok;
}

pub fn ra8_vin_dispatch() void {
    vin.dispatch(Hw{}, &state_slot.ptr().*);
}

pub fn ra8_vin_enter_stop() u16 {
    Hw.write32(Hw{}, vin.off_mc, Hw.read32(Hw{}, vin.off_mc) & ~vin.mc_me);
    Hw.write32(Hw{}, vin.off_fc, 0);
    return common.ra8_mstp_disable(vin.mstp_mipi_csi);
}

pub fn ra8_vin_exit_stop() u16 {
    return common.ra8_mstp_enable(vin.mstp_mipi_csi);
}

pub fn ra8_vin_capture_start(buf: ?*anyopaque, w: u16, h: u16, format: u8) u16 {
    return vin.captureStart(Hw{}, &state_slot.ptr().*, buf, w, h, format);
}

pub fn ra8_vin_capture_stop() u16 {
    return ra8_vin_capture_disarm();
}

pub fn ra8_vin_set_window(x: u16, y: u16, w: u16, h: u16) u16 {
    return vin.setWindow(Hw{}, x, y, w, h);
}

pub fn ra8_vin_attach_frame_handler(func: ?vin.FrameFn, ctx: ?*anyopaque) u16 {
    state_slot.ptr().*.frame_fn = func;
    state_slot.ptr().*.frame_ctx = ctx;
    return vin.ok;
}
