//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NSC veneers for EK-RA8D2 panel backlight, user push-buttons, and touch.

const nsc_options = @import("nsc_options");
const abi = @import("internal/types.zig");
const cmse = @import("internal/cmse.zig");

const s_tag: [*:0]const u8 = "nsc.panel";

inline fn nullErr(msg: [*:0]const u8) abi.Err {
    abi.ra8_log_emit_error(s_tag, msg);
    return abi.k_ra8_err_null_ptr;
}
const k_ra8_board_sw_count: u8 = 2;
const k_ra8_board_sw_pressed: u8 = 1;
const k_ra8_board_lcd_reset_l: u16 = 0x0606;
const k_ra8_level_low: u8 = 0;
const k_ra8_level_high: u8 = 1;
const k_ra8_board_glcdc_fmt_rgb565: u8 = 2;
const k_ra8_touch_max_points: usize = 5;

const board_abi = @import("ra8_board_ek_ra8d2").abi;
const hal_abi = @import("ra8_hal").abi;
const board = struct {
    const ra8_board_backlight_init = board_abi.ra8_board_backlight_init;
    const ra8_board_backlight_set = board_abi.ra8_board_backlight_set;
    const ra8_board_backlight_set_brightness = board_abi.ra8_board_backlight_set_brightness;
    fn ra8_board_backlight_caps(out_caps: *abi.BacklightCaps) abi.Err {
        return board_abi.ra8_board_backlight_caps(out_caps);
    }
    const ra8_board_sw_init = board_abi.ra8_board_sw_init;
    const ra8_board_sw_read = board_abi.ra8_board_sw_read;
    const ra8_board_lcd_panel_power_on = board_abi.ra8_board_lcd_panel_power_on;
    const ra8_gpio_output_init = hal_abi.ra8_gpio_output_init;
    const ra8_gpio_write = hal_abi.ra8_gpio_write;
    const ra8_board_glcdc_init = board_abi.ra8_board_glcdc_init;
    fn ra8_board_touch_open(cfg: *const abi.TouchCfg) abi.Err {
        return board_abi.ra8_board_touch_open(cfg);
    }
    fn ra8_touch_read(out_points: [*]abi.TouchPoint, max_count: u8, got_count: *u8) abi.Err {
        return hal_abi.ra8_touch_read(out_points, max_count, got_count);
    }
};

fn backlightInit(initial_on: bool) callconv(.c) abi.Err {
    if (!nsc_options.has_ek_ra8d2_panel) return abi.k_ra8_err_not_supported;
    return board.ra8_board_backlight_init(initial_on);
}

fn backlightSet(on: bool) callconv(.c) abi.Err {
    if (!nsc_options.has_ek_ra8d2_panel) return abi.k_ra8_err_not_supported;
    return board.ra8_board_backlight_set(on);
}

fn backlightSetBrightness(percent: u8) callconv(.c) abi.Err {
    if (!nsc_options.has_ek_ra8d2_panel) return abi.k_ra8_err_not_supported;
    return board.ra8_board_backlight_set_brightness(percent);
}

fn backlightGetCaps(out_caps: ?*abi.BacklightCaps) callconv(.c) abi.Err {
    const caps_ptr = out_caps orelse return nullErr("backlight_get_caps: out_caps");
    if (!cmse.nsRangeRW(caps_ptr, @sizeOf(abi.BacklightCaps))) return abi.k_ra8_err_invalid_arg;
    if (!nsc_options.has_ek_ra8d2_panel) return abi.k_ra8_err_not_supported;
    var board_caps: abi.BacklightCaps = .{};
    const err = board.ra8_board_backlight_caps(&board_caps);
    if (err != abi.k_ra8_ok) return err;
    caps_ptr.* = board_caps;
    return abi.k_ra8_ok;
}

fn swInit(sw_id: u8) callconv(.c) abi.Err {
    if (!nsc_options.has_ek_ra8d2_panel) return abi.k_ra8_err_not_supported;
    if (sw_id >= k_ra8_board_sw_count) return abi.k_ra8_err_invalid_arg;
    return board.ra8_board_sw_init(sw_id);
}

fn swRead(sw_id: u8, out_pressed: ?*bool) callconv(.c) abi.Err {
    const pressed_ptr = out_pressed orelse return nullErr("sw_read: out_pressed");
    if (!cmse.nsRangeRW(pressed_ptr, @sizeOf(bool))) return abi.k_ra8_err_invalid_arg;
    if (!nsc_options.has_ek_ra8d2_panel) return abi.k_ra8_err_not_supported;
    if (sw_id >= k_ra8_board_sw_count) return abi.k_ra8_err_invalid_arg;
    var state: u8 = 0;
    const err = board.ra8_board_sw_read(sw_id, &state);
    if (err != abi.k_ra8_ok) return err;
    pressed_ptr.* = (state == k_ra8_board_sw_pressed);
    return abi.k_ra8_ok;
}

fn lcdPanelPowerOn() callconv(.c) abi.Err {
    if (!nsc_options.has_ek_ra8d2_panel) return abi.k_ra8_err_not_supported;
    return board.ra8_board_lcd_panel_power_on();
}

fn lcdPanelResetInit(high: bool) callconv(.c) abi.Err {
    if (!nsc_options.has_ek_ra8d2_panel) return abi.k_ra8_err_not_supported;
    return board.ra8_gpio_output_init(k_ra8_board_lcd_reset_l, if (high) k_ra8_level_high else k_ra8_level_low);
}

fn lcdPanelResetWrite(high: bool) callconv(.c) abi.Err {
    if (!nsc_options.has_ek_ra8d2_panel) return abi.k_ra8_err_not_supported;
    return board.ra8_gpio_write(k_ra8_board_lcd_reset_l, if (high) k_ra8_level_high else k_ra8_level_low);
}

fn boardGlcdcInit(fmt: u8) callconv(.c) abi.Err {
    if (!nsc_options.has_ek_ra8d2_panel) return abi.k_ra8_err_not_supported;
    if (fmt > k_ra8_board_glcdc_fmt_rgb565) return abi.k_ra8_err_invalid_arg;
    return board.ra8_board_glcdc_init(fmt);
}

fn boardTouchOpen(cfg: ?*const abi.TouchCfg) callconv(.c) abi.Err {
    const cfg_ptr = cfg orelse return nullErr("board_touch_open: cfg");
    if (!cmse.nsRangeR(cfg_ptr, @sizeOf(abi.TouchCfg))) return abi.k_ra8_err_invalid_arg;
    if (!nsc_options.has_ek_ra8d2_panel) return abi.k_ra8_err_not_supported;
    const board_cfg = cfg_ptr.*;
    return board.ra8_board_touch_open(&board_cfg);
}

fn touchRead(out_points: ?[*]abi.TouchPoint, max_count: u8, out_got_count: ?*u8) callconv(.c) abi.Err {
    const got_ptr = out_got_count orelse return nullErr("touch_read: out_got_count");
    if (!cmse.nsRangeRW(got_ptr, @sizeOf(u8))) return abi.k_ra8_err_invalid_arg;
    if (max_count == 0) return abi.k_ra8_err_invalid_arg;
    const pts_ptr = out_points orelse return nullErr("touch_read: out_points");
    if (!cmse.nsRangeRW(pts_ptr, @as(u32, max_count) * @sizeOf(abi.TouchPoint))) {
        return abi.k_ra8_err_invalid_arg;
    }
    if (!nsc_options.has_ek_ra8d2_panel) {
        got_ptr.* = 0;
        return abi.k_ra8_err_not_supported;
    }
    var sec_pts: [k_ra8_touch_max_points]abi.TouchPoint = undefined;
    const cap: u8 = @min(max_count, @as(u8, k_ra8_touch_max_points));
    var got: u8 = 0;
    const err = board.ra8_touch_read(&sec_pts, cap, &got);
    if (err != abi.k_ra8_ok) {
        got_ptr.* = 0;
        return err;
    }
    if (got > cap) {
        got_ptr.* = 0;
        return abi.k_ra8_err_invalid_arg;
    }
    var i: usize = 0;
    while (i < got) : (i += 1) {
        pts_ptr[i] = sec_pts[i];
    }
    got_ptr.* = got;
    return abi.k_ra8_ok;
}

comptime {
    cmse.exportVeneer("ra8_nsc_backlight_init", &backlightInit, .u16_err);
    cmse.exportVeneer("ra8_nsc_backlight_set", &backlightSet, .u16_err);
    if (nsc_options.full_nsc_surface) {
        cmse.exportVeneer("ra8_nsc_backlight_set_brightness", &backlightSetBrightness, .u16_err);
    }
    cmse.exportVeneer("ra8_nsc_backlight_get_caps", &backlightGetCaps, .u16_err);
    cmse.exportVeneer("ra8_nsc_sw_init", &swInit, .u16_err);
    cmse.exportVeneer("ra8_nsc_sw_read", &swRead, .u16_err);
    if (nsc_options.full_nsc_surface) {
        cmse.exportVeneer("ra8_nsc_lcd_panel_power_on", &lcdPanelPowerOn, .u16_err);
    }
    cmse.exportVeneer("ra8_nsc_lcd_panel_reset_init", &lcdPanelResetInit, .u16_err);
    cmse.exportVeneer("ra8_nsc_lcd_panel_reset_write", &lcdPanelResetWrite, .u16_err);
    cmse.exportVeneer("ra8_nsc_board_glcdc_init", &boardGlcdcInit, .u16_err);
    cmse.exportVeneer("ra8_nsc_board_touch_open", &boardTouchOpen, .u16_err);
    cmse.exportVeneer("ra8_nsc_touch_read", &touchRead, .u16_err);
}
