//! Non-Secure RTOS timebase and NSC adapter shims for `ra8_display_pal`.
//!
//! Copyright (c) 2026 Brighton Sikarskie
//! SPDX-License-Identifier: MIT

const t = @import("er_types");
const guard = @import("er_nsc_guard");

extern fn fw_os_thread_sleep_ms(ms: u32) callconv(.c) void;
extern fn fw_os_uptime_ms() callconv(.c) u32;

extern fn ra8_nsc_lcd_panel_reset_init(high: bool) callconv(.c) t.ra8_err_t;
extern fn ra8_nsc_lcd_panel_reset_write(high: bool) callconv(.c) t.ra8_err_t;
extern fn ra8_nsc_backlight_init(initial_on: bool) callconv(.c) t.ra8_err_t;
extern fn ra8_nsc_board_glcdc_init(fmt: u8) callconv(.c) t.ra8_err_t;
extern fn ra8_nsc_glcdc_init(cfg: ?*const anyopaque) callconv(.c) t.ra8_err_t;
extern fn ra8_nsc_glcdc_set_background_color(argb: u32) callconv(.c) t.ra8_err_t;
extern fn ra8_nsc_glcdc_start(enable: bool) callconv(.c) t.ra8_err_t;
extern fn ra8_nsc_glcdc_layer1_show(fb_addr: usize) callconv(.c) t.ra8_err_t;
extern fn ra8_nsc_glcdc_deinit() callconv(.c) t.ra8_err_t;
extern fn ra8_nsc_dcache_clean_by_addr(addr: *const anyopaque, size: u32) callconv(.c) t.ra8_err_t;

pub export fn ra8_delay_ms(ms: u32) callconv(.c) void {
    fw_os_thread_sleep_ms(if (ms == 0) 1 else ms);
}

pub export fn ra8_time_ms() callconv(.c) u32 {
    return fw_os_uptime_ms();
}

pub export fn ra8_board_lcd_panel_power_on() callconv(.c) t.ra8_err_t {
    const k_reset_pulse_ms: u32 = 50;
    var g = guard.enter();
    var err = ra8_nsc_lcd_panel_reset_init(false);
    guard.exit(g);
    if (err != t.k_ra8_ok) return err;
    ra8_delay_ms(k_reset_pulse_ms);

    g = guard.enter();
    err = ra8_nsc_lcd_panel_reset_write(true);
    guard.exit(g);
    if (err != t.k_ra8_ok) return err;
    ra8_delay_ms(k_reset_pulse_ms);

    g = guard.enter();
    err = ra8_nsc_backlight_init(true);
    guard.exit(g);
    return err;
}

pub export fn ra8_board_glcdc_init(fmt: u8) callconv(.c) t.ra8_err_t {
    const g = guard.enter();
    const err = ra8_nsc_board_glcdc_init(fmt);
    guard.exit(g);
    return err;
}

pub export fn ra8_glcdc_init(cfg: ?*const anyopaque) callconv(.c) t.ra8_err_t {
    const g = guard.enter();
    const err = ra8_nsc_glcdc_init(cfg);
    guard.exit(g);
    return err;
}

pub export fn ra8_glcdc_set_background_color(argb: u32) callconv(.c) t.ra8_err_t {
    const g = guard.enter();
    const err = ra8_nsc_glcdc_set_background_color(argb);
    guard.exit(g);
    return err;
}

pub export fn ra8_glcdc_start(enable: bool) callconv(.c) t.ra8_err_t {
    const g = guard.enter();
    const err = ra8_nsc_glcdc_start(enable);
    guard.exit(g);
    return err;
}

pub export fn ra8_glcdc_layer1_show(fb_addr: usize) callconv(.c) t.ra8_err_t {
    const g = guard.enter();
    const err = ra8_nsc_glcdc_layer1_show(fb_addr);
    guard.exit(g);
    return err;
}

pub export fn ra8_glcdc_deinit() callconv(.c) t.ra8_err_t {
    const g = guard.enter();
    const err = ra8_nsc_glcdc_deinit();
    guard.exit(g);
    return err;
}

pub export fn ra8_cache_dcache_clean_by_addr(addr_opt: ?*const anyopaque, size: u32) callconv(.c) t.ra8_err_t {
    const addr = addr_opt orelse return t.k_ra8_err_null_ptr;
    const g = guard.enter();
    const err = ra8_nsc_dcache_clean_by_addr(addr, size);
    guard.exit(g);
    return err;
}

pub export fn ra8_board_sdhi_pins_init() callconv(.c) t.ra8_err_t {
    return t.k_ra8_ok;
}

pub export fn ra8_webp_imgdec_bind(out: ?*anyopaque, scratch: ?*anyopaque) callconv(.c) t.ra8_err_t {
    _ = out;
    _ = scratch;
    return t.k_ra8_err_not_supported;
}

pub export fn ra8_jpeg_imgdec_bind(out: ?*anyopaque) callconv(.c) t.ra8_err_t {
    _ = out;
    return t.k_ra8_err_not_supported;
}
