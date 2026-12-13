//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for VIN CSI-2 video input capture, CSC, UDS scaling, LUT, and IRQ
//! dispatch (was ra8_vin.c).

const common = @import("abi_common.zig");
const vin = @import("internal/vin.zig");

const tag = "VIN";
var s_state: vin.State = .{};

extern fn ra8_mstp_enable(id: u16) u16;
extern fn ra8_mstp_disable(id: u16) u16;

const Hw = struct {
    pub fn read32(_: Hw, off: usize) u32 {
        return @as(*const volatile u32, @ptrFromInt(vin.base_addr + off)).*;
    }
    pub fn write32(_: Hw, off: usize, val: u32) void {
        @as(*volatile u32, @ptrFromInt(vin.base_addr + off)).* = val;
    }
    pub fn waitEval(_: Hw, off: usize, iter: u32, cond: bool) bool {
        return common.waitEval(@as(*const volatile anyopaque, @ptrFromInt(vin.base_addr + off)), iter, cond);
    }
    pub fn mstpEnable(_: Hw, id: u16) u16 {
        return ra8_mstp_enable(id);
    }
    pub fn mstpDisable(_: Hw, id: u16) u16 {
        return ra8_mstp_disable(id);
    }
    pub fn err(_: Hw, msg: [*:0]const u8) void {
        common.ra8_log_emit_error(tag, msg);
    }
    pub fn errVal(_: Hw, msg: [*:0]const u8, val: u32) void {
        common.ra8_log_emit_error_val(tag, msg, val);
    }
    pub fn info(_: Hw, msg: [*:0]const u8) void {
        common.ra8_log_emit_info(tag, msg);
    }
    pub fn infoVal(_: Hw, msg: [*:0]const u8, val: u32) void {
        common.ra8_log_emit_info_val(tag, msg, val);
    }
};

export fn ra8_vin_init(cfg: ?*const vin.Config) u16 {
    return vin.init(Hw{}, cfg);
}

export fn ra8_vin_deinit() u16 {
    return vin.deinit(Hw{}, &s_state);
}

export fn ra8_vin_reset() u16 {
    return vin.reset(Hw{});
}

export fn ra8_vin_capture_arm(mode: u8) u16 {
    return vin.captureArm(Hw{}, mode);
}

export fn ra8_vin_capture_disarm() u16 {
    return vin.captureDisarm(Hw{});
}

export fn ra8_vin_set_preclip(window: ?*const vin.Preclip) u16 {
    return vin.setPreclip(Hw{}, window);
}

export fn ra8_vin_set_uds_scale(scale: ?*const vin.UdsScale) u16 {
    return vin.setUdsScale(Hw{}, scale);
}

export fn ra8_vin_set_uds_passband(v_bwidth: u8, h_bwidth: u8) u16 {
    return vin.setUdsPassband(Hw{}, v_bwidth, h_bwidth);
}

export fn ra8_vin_set_uds_clip(v_size: u16, h_size: u16) u16 {
    return vin.setUdsClip(Hw{}, v_size, h_size);
}

export fn ra8_vin_set_uds_ctrl(ctrl: ?*const vin.UdsCtrl) u16 {
    return vin.setUdsCtrl(Hw{}, ctrl);
}

export fn ra8_vin_enable_scaling(enable: bool) u16 {
    Hw.write32(Hw{}, vin.off_mc, (Hw.read32(Hw{}, vin.off_mc) & ~vin.mc_scle) | (if (enable) vin.mc_scle else 0));
    return vin.ok;
}

export fn ra8_vin_lut_program(y_table: ?[*]const u8, cb_table: ?[*]const u8, cr_table: ?[*]const u8, enable: bool) u16 {
    return vin.lutProgram(Hw{}, y_table, cb_table, cr_table, enable);
}

export fn ra8_vin_set_yc_to_rgb(coeffs: ?*const vin.YcToRgb) u16 {
    return vin.setYcToRgb(Hw{}, coeffs);
}

export fn ra8_vin_set_rgb_to_yc(channel: u8, row: ?*const vin.RgbToYcChan) u16 {
    return vin.setRgbToYc(Hw{}, channel, row);
}

export fn ra8_vin_set_dithering(mode: u8, direction: bool) u16 {
    return vin.setDithering(Hw{}, mode, direction);
}

export fn ra8_vin_set_yuv444_mode(mode: u8) u16 {
    return vin.setYuv444Mode(Hw{}, mode);
}

export fn ra8_vin_set_interlace_mode(mode: u8) u16 {
    return vin.setInterlaceMode(Hw{}, mode);
}

export fn ra8_vin_set_data_mode(mode: ?*const vin.DataMode) u16 {
    return vin.setDataMode(Hw{}, mode);
}

export fn ra8_vin_set_csi_input(input: ?*const vin.CsiInput) u16 {
    return vin.setCsiInput(Hw{}, input);
}

export fn ra8_vin_set_field_detect(detect: ?*const vin.FieldDetect) u16 {
    return vin.setFieldDetect(Hw{}, detect);
}

export fn ra8_vin_set_framebuffers(mb1: u32, mb2: u32, mb3: u32) u16 {
    return vin.setFramebuffers(Hw{}, mb1, mb2, mb3);
}

export fn ra8_vin_set_uv_offset(uv_addr: u32) u16 {
    if ((uv_addr & vin.mb_align_mask) != 0) return vin.invalid_arg;
    Hw.write32(Hw{}, vin.off_uvaof, uv_addr);
    return vin.ok;
}

export fn ra8_vin_get_status(out_mask: ?*u32) u16 {
    const out = out_mask orelse {
        Hw.err(Hw{}, "out_mask must not be nullptr");
        return vin.null_ptr;
    };
    out.* = Hw.read32(Hw{}, vin.off_ints);
    return vin.ok;
}

export fn ra8_vin_clear_status(mask: u32) u16 {
    Hw.write32(Hw{}, vin.off_ints, mask & vin.int_w1c_mask);
    return vin.ok;
}

export fn ra8_vin_get_module_status(out_status: ?*vin.ModuleStatus) u16 {
    return vin.getModuleStatus(Hw{}, out_status);
}

export fn ra8_vin_get_line_count(out_count: ?*u16) u16 {
    const out = out_count orelse {
        Hw.err(Hw{}, "out_count must not be nullptr");
        return vin.null_ptr;
    };
    out.* = @truncate(Hw.read32(Hw{}, vin.off_lc) & 0xFFF);
    return vin.ok;
}

export fn ra8_vin_get_active_buffer(out_id: ?*u8) u16 {
    const out = out_id orelse {
        Hw.err(Hw{}, "out_id must not be nullptr");
        return vin.null_ptr;
    };
    out.* = @truncate((Hw.read32(Hw{}, vin.off_ms) >> 3) & 3);
    return vin.ok;
}

export fn ra8_vin_set_interrupt_enable(mask: u32) u16 {
    Hw.write32(Hw{}, vin.off_ie, mask);
    return vin.ok;
}

export fn ra8_vin_set_scanline_compare(line: u16) u16 {
    if (line > 0xFFF) return vin.invalid_arg;
    Hw.write32(Hw{}, vin.off_si, line);
    return vin.ok;
}

export fn ra8_vin_attach_handler(func: ?vin.EventFn, ctx: ?*anyopaque) u16 {
    s_state.ev_fn = func;
    s_state.ev_ctx = ctx;
    return vin.ok;
}

export fn ra8_vin_dispatch() void {
    vin.dispatch(Hw{}, &s_state);
}

export fn ra8_vin_enter_stop() u16 {
    Hw.write32(Hw{}, vin.off_mc, Hw.read32(Hw{}, vin.off_mc) & ~vin.mc_me);
    Hw.write32(Hw{}, vin.off_fc, 0);
    return ra8_mstp_disable(vin.mstp_mipi_csi);
}

export fn ra8_vin_exit_stop() u16 {
    return ra8_mstp_enable(vin.mstp_mipi_csi);
}

export fn ra8_vin_capture_start(buf: ?*anyopaque, w: u16, h: u16, format: u8) u16 {
    return vin.captureStart(Hw{}, &s_state, buf, w, h, format);
}

export fn ra8_vin_capture_stop() u16 {
    return ra8_vin_capture_disarm();
}

export fn ra8_vin_set_window(x: u16, y: u16, w: u16, h: u16) u16 {
    return vin.setWindow(Hw{}, x, y, w, h);
}

export fn ra8_vin_attach_frame_handler(func: ?vin.FrameFn, ctx: ?*anyopaque) u16 {
    s_state.frame_fn = func;
    s_state.frame_ctx = ctx;
    return vin.ok;
}
