//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig facade module for `ra8_nsc` (zero `export fn`, zero `extern fn`).
//! Re-exports shared NSC ABI structs and forwards calls to the `libra8_nsc.a`
//! CMSE veneer symbols via `@extern`.

const types = @import("internal/types.zig");

pub const Err = types.Err;
pub const SciCfg = types.SciCfg;
pub const I3cCfg = types.I3cCfg;
pub const SpiCfg = types.SpiCfg;
pub const GptCfg = types.GptCfg;
pub const GlcdcConfig = types.GlcdcConfig;
pub const DrwConfig = types.DrwConfig;
pub const DrwRect = types.DrwRect;
pub const LpmConfig = types.LpmConfig;
pub const IpcConfig = types.IpcConfig;
pub const WdtCfg = types.WdtCfg;
pub const BacklightCaps = types.BacklightCaps;
pub const TouchCfg = types.TouchCfg;
pub const TouchPoint = types.TouchPoint;

inline fn sym(comptime Fn: type, comptime name: []const u8) *const Fn {
    return @extern(*const Fn, .{ .name = name });
}

pub fn ra8_nsc_acmphs_init() Err {
    return sym(fn () callconv(.c) Err, "ra8_nsc_acmphs_init")();
}
pub fn ra8_nsc_acmphs_read_output(channel: u8, out: ?*u8) Err {
    return sym(fn (u8, ?*u8) callconv(.c) Err, "ra8_nsc_acmphs_read_output")(channel, out);
}
pub fn ra8_nsc_adc_init() Err {
    return sym(fn () callconv(.c) Err, "ra8_nsc_adc_init")();
}
pub fn ra8_nsc_adc_read_channel(channel: u8, out_raw: ?*u16) Err {
    return sym(fn (u8, ?*u16) callconv(.c) Err, "ra8_nsc_adc_read_channel")(channel, out_raw);
}
pub fn ra8_nsc_backlight_get_caps(out_caps: ?*BacklightCaps) Err {
    return sym(fn (?*BacklightCaps) callconv(.c) Err, "ra8_nsc_backlight_get_caps")(out_caps);
}
pub fn ra8_nsc_backlight_init(initial_on: bool) Err {
    return sym(fn (bool) callconv(.c) Err, "ra8_nsc_backlight_init")(initial_on);
}
pub fn ra8_nsc_backlight_set(on: bool) Err {
    return sym(fn (bool) callconv(.c) Err, "ra8_nsc_backlight_set")(on);
}
pub fn ra8_nsc_backlight_set_brightness(percent: u8) Err {
    return sym(fn (u8) callconv(.c) Err, "ra8_nsc_backlight_set_brightness")(percent);
}
pub fn ra8_nsc_board_glcdc_init(fmt: u8) Err {
    return sym(fn (u8) callconv(.c) Err, "ra8_nsc_board_glcdc_init")(fmt);
}
pub fn ra8_nsc_board_touch_open(cfg: ?*const anyopaque) Err {
    return sym(fn (?*const anyopaque) callconv(.c) Err, "ra8_nsc_board_touch_open")(cfg);
}
pub fn ra8_nsc_cgc_get_clock_hz(id: u8, hz_out: ?*u32) Err {
    return sym(fn (u8, ?*u32) callconv(.c) Err, "ra8_nsc_cgc_get_clock_hz")(id, hz_out);
}
pub fn ra8_nsc_cgc_pll2_enable(mul_int: u8, mul_quarters: u8, p_div_code: u8) Err {
    return sym(fn (u8, u8, u8) callconv(.c) Err, "ra8_nsc_cgc_pll2_enable")(mul_int, mul_quarters, p_div_code);
}
pub fn ra8_nsc_cgc_usbfs_clock_enable() Err {
    return sym(fn () callconv(.c) Err, "ra8_nsc_cgc_usbfs_clock_enable")();
}
pub fn ra8_nsc_crc_compute(data: ?*const anyopaque, len: u32, out_crc: ?*u32) Err {
    return sym(fn (?*const anyopaque, u32, ?*u32) callconv(.c) Err, "ra8_nsc_crc_compute")(data, len, out_crc);
}
pub fn ra8_nsc_crc_init(poly: u8) Err {
    return sym(fn (u8) callconv(.c) Err, "ra8_nsc_crc_init")(poly);
}
pub fn ra8_nsc_dac_b_init() Err {
    return sym(fn () callconv(.c) Err, "ra8_nsc_dac_b_init")();
}
pub fn ra8_nsc_dac_b_write(channel: u8, value: u16) Err {
    return sym(fn (u8, u16) callconv(.c) Err, "ra8_nsc_dac_b_write")(channel, value);
}
pub fn ra8_nsc_dcache_clean_by_addr(addr: ?*const anyopaque, size: u32) Err {
    return sym(fn (?*const anyopaque, u32) callconv(.c) Err, "ra8_nsc_dcache_clean_by_addr")(addr, size);
}
pub fn ra8_nsc_drw_deinit() Err {
    return sym(fn () callconv(.c) Err, "ra8_nsc_drw_deinit")();
}
pub fn ra8_nsc_drw_fill_rect(rect: ?*const DrwRect) Err {
    return sym(fn (?*const DrwRect) callconv(.c) Err, "ra8_nsc_drw_fill_rect")(rect);
}
pub fn ra8_nsc_drw_init(cfg: ?*const DrwConfig, height_px: u16) Err {
    return sym(fn (?*const DrwConfig, u16) callconv(.c) Err, "ra8_nsc_drw_init")(cfg, height_px);
}
pub fn ra8_nsc_dualcore_notify_cpu1() Err {
    return sym(fn () callconv(.c) Err, "ra8_nsc_dualcore_notify_cpu1")();
}
pub fn ra8_nsc_dualcore_park_m85(max_wake_iters: u32, out_woken: ?*u32) Err {
    return sym(fn (u32, ?*u32) callconv(.c) Err, "ra8_nsc_dualcore_park_m85")(max_wake_iters, out_woken);
}
pub fn ra8_nsc_dualcore_start_m33(cpu1_mram_base: usize, cpu1_stack_top: usize) Err {
    return sym(fn (usize, usize) callconv(.c) Err, "ra8_nsc_dualcore_start_m33")(cpu1_mram_base, cpu1_stack_top);
}
pub fn ra8_nsc_eth_bind(netif: ?*const anyopaque) Err {
    return sym(fn (?*const anyopaque) callconv(.c) Err, "ra8_nsc_eth_bind")(netif);
}
pub fn ra8_nsc_eth_init() Err {
    return sym(fn () callconv(.c) Err, "ra8_nsc_eth_init")();
}
pub fn ra8_nsc_eth_recv(ns_buf: ?*anyopaque, inout_len: ?*u16) Err {
    return sym(fn (?*anyopaque, ?*u16) callconv(.c) Err, "ra8_nsc_eth_recv")(ns_buf, inout_len);
}
pub fn ra8_nsc_eth_send(ns_frame: ?*const anyopaque, len: u16) Err {
    return sym(fn (?*const anyopaque, u16) callconv(.c) Err, "ra8_nsc_eth_send")(ns_frame, len);
}
pub fn ra8_nsc_flash_bank_config(raw_value: u32) Err {
    return sym(fn (u32) callconv(.c) Err, "ra8_nsc_flash_bank_config")(raw_value);
}
pub fn ra8_nsc_glcdc_deinit() Err {
    return sym(fn () callconv(.c) Err, "ra8_nsc_glcdc_deinit")();
}
pub fn ra8_nsc_glcdc_init(cfg: ?*const anyopaque) Err {
    return sym(fn (?*const anyopaque) callconv(.c) Err, "ra8_nsc_glcdc_init")(cfg);
}
pub fn ra8_nsc_glcdc_layer1_show(fb_addr: usize) Err {
    return sym(fn (usize) callconv(.c) Err, "ra8_nsc_glcdc_layer1_show")(fb_addr);
}
pub fn ra8_nsc_glcdc_set_background_color(argb: u32) Err {
    return sym(fn (u32) callconv(.c) Err, "ra8_nsc_glcdc_set_background_color")(argb);
}
pub fn ra8_nsc_glcdc_start(enable: bool) Err {
    return sym(fn (bool) callconv(.c) Err, "ra8_nsc_glcdc_start")(enable);
}
pub fn ra8_nsc_gpt_init(channel: u8, cfg: ?*const anyopaque) Err {
    return sym(fn (u8, ?*const anyopaque) callconv(.c) Err, "ra8_nsc_gpt_init")(channel, cfg);
}
pub fn ra8_nsc_gpt_read(channel: u8, out: ?*u32) Err {
    return sym(fn (u8, ?*u32) callconv(.c) Err, "ra8_nsc_gpt_read")(channel, out);
}
pub fn ra8_nsc_iic_init(channel: u8, cfg: ?*const anyopaque) Err {
    return sym(fn (u8, ?*const anyopaque) callconv(.c) Err, "ra8_nsc_iic_init")(channel, cfg);
}
pub fn ra8_nsc_iic_read(channel: u8, target_7b: u8, out_buf: ?*anyopaque, len: u32) Err {
    return sym(fn (u8, u8, ?*anyopaque, u32) callconv(.c) Err, "ra8_nsc_iic_read")(channel, target_7b, out_buf, len);
}
pub fn ra8_nsc_iic_write(channel: u8, target_7b: u8, data: ?*const anyopaque, len: u32) Err {
    return sym(fn (u8, u8, ?*const anyopaque, u32) callconv(.c) Err, "ra8_nsc_iic_write")(channel, target_7b, data, len);
}
pub fn ra8_nsc_key_vault_challenge(slot: u16, ns_chal: ?*const anyopaque, ns_digest: ?*anyopaque) Err {
    return sym(fn (u16, ?*const anyopaque, ?*anyopaque) callconv(.c) Err, "ra8_nsc_key_vault_challenge")(slot, ns_chal, ns_digest);
}
pub fn ra8_nsc_lcd_panel_power_on() Err {
    return sym(fn () callconv(.c) Err, "ra8_nsc_lcd_panel_power_on")();
}
pub fn ra8_nsc_lcd_panel_reset_init(high: bool) Err {
    return sym(fn (bool) callconv(.c) Err, "ra8_nsc_lcd_panel_reset_init")(high);
}
pub fn ra8_nsc_lcd_panel_reset_write(high: bool) Err {
    return sym(fn (bool) callconv(.c) Err, "ra8_nsc_lcd_panel_reset_write")(high);
}
pub fn ra8_nsc_log_emit(tag: ?[*:0]const u8, message: ?[*:0]const u8) Err {
    return sym(fn (?[*:0]const u8, ?[*:0]const u8) callconv(.c) Err, "ra8_nsc_log_emit")(tag, message);
}
pub fn ra8_nsc_lpm_get_wake_count(out_count: ?*u32) Err {
    return sym(fn (?*u32) callconv(.c) Err, "ra8_nsc_lpm_get_wake_count")(out_count);
}
pub fn ra8_nsc_lpm_idle_disarm() Err {
    return sym(fn () callconv(.c) Err, "ra8_nsc_lpm_idle_disarm")();
}
pub fn ra8_nsc_lpm_idle_prepare() Err {
    return sym(fn () callconv(.c) Err, "ra8_nsc_lpm_idle_prepare")();
}
pub fn ra8_nsc_lpm_standby_ms(period_ms: u32) Err {
    return sym(fn (u32) callconv(.c) Err, "ra8_nsc_lpm_standby_ms")(period_ms);
}
pub fn ra8_nsc_ota_commit(target_bank: u8) Err {
    return sym(fn (u8) callconv(.c) Err, "ra8_nsc_ota_commit")(target_bank);
}
pub fn ra8_nsc_pdm_init() Err {
    return sym(fn () callconv(.c) Err, "ra8_nsc_pdm_init")();
}
pub fn ra8_nsc_periph_init() Err {
    return sym(fn () callconv(.c) Err, "ra8_nsc_periph_init")();
}
pub fn ra8_nsc_sci_getc(channel: u8, out_byte: ?*u8) Err {
    return sym(fn (u8, ?*u8) callconv(.c) Err, "ra8_nsc_sci_getc")(channel, out_byte);
}
pub fn ra8_nsc_sci_init(channel: u8, cfg: ?*const anyopaque) Err {
    return sym(fn (u8, ?*const anyopaque) callconv(.c) Err, "ra8_nsc_sci_init")(channel, cfg);
}
pub fn ra8_nsc_sci_putc(channel: u8, byte: u8) Err {
    return sym(fn (u8, u8) callconv(.c) Err, "ra8_nsc_sci_putc")(channel, byte);
}
pub fn ra8_nsc_sdramc_init() Err {
    return sym(fn () callconv(.c) Err, "ra8_nsc_sdramc_init")();
}
pub fn ra8_nsc_spi_init(channel: u8, cfg: ?*const anyopaque) Err {
    return sym(fn (u8, ?*const anyopaque) callconv(.c) Err, "ra8_nsc_spi_init")(channel, cfg);
}
pub fn ra8_nsc_spi_read(channel: u8, rx: ?*anyopaque, len: u32, bit_width: u8) Err {
    return sym(fn (u8, ?*anyopaque, u32, u8) callconv(.c) Err, "ra8_nsc_spi_read")(channel, rx, len, bit_width);
}
pub fn ra8_nsc_spi_write(channel: u8, tx: ?*const anyopaque, len: u32, bit_width: u8) Err {
    return sym(fn (u8, ?*const anyopaque, u32, u8) callconv(.c) Err, "ra8_nsc_spi_write")(channel, tx, len, bit_width);
}
pub fn ra8_nsc_spi_write_read(ch_bw: u32, tx: ?*const anyopaque, rx: ?*anyopaque, len: u32) Err {
    return sym(fn (u32, ?*const anyopaque, ?*anyopaque, u32) callconv(.c) Err, "ra8_nsc_spi_write_read")(ch_bw, tx, rx, len);
}
pub fn ra8_nsc_spi_xfer8(channel: u8, tx: u8, rx: ?*u8) Err {
    return sym(fn (u8, u8, ?*u8) callconv(.c) Err, "ra8_nsc_spi_xfer8")(channel, tx, rx);
}
pub fn ra8_nsc_sw_init(sw_id: u8) Err {
    return sym(fn (u8) callconv(.c) Err, "ra8_nsc_sw_init")(sw_id);
}
pub fn ra8_nsc_sw_read(sw_id: u8, out_pressed: ?*bool) Err {
    return sym(fn (u8, ?*bool) callconv(.c) Err, "ra8_nsc_sw_read")(sw_id, out_pressed);
}
pub fn ra8_nsc_touch_read(out_points: ?*anyopaque, max_count: u8, out_got_count: ?*u8) Err {
    return sym(fn (?*anyopaque, u8, ?*u8) callconv(.c) Err, "ra8_nsc_touch_read")(out_points, max_count, out_got_count);
}
pub fn ra8_nsc_usb_attach(speed: u8, attached: bool) Err {
    return sym(fn (u8, bool) callconv(.c) Err, "ra8_nsc_usb_attach")(speed, attached);
}
pub fn ra8_nsc_usb_init(speed: u8) Err {
    return sym(fn (u8) callconv(.c) Err, "ra8_nsc_usb_init")(speed);
}
pub fn ra8_nsc_wdt_refresh() void {
    sym(fn () callconv(.c) void, "ra8_nsc_wdt_refresh")();
}
pub fn ra8_nsc_wdt_start() Err {
    return sym(fn () callconv(.c) Err, "ra8_nsc_wdt_start")();
}
pub fn ra8_nsc_xspi_read(flash_off: u32, ns_dst: ?*anyopaque, len: u32) Err {
    return sym(fn (u32, ?*anyopaque, u32) callconv(.c) Err, "ra8_nsc_xspi_read")(flash_off, ns_dst, len);
}
pub fn ra8_nsc_xspi_status(instance: u8, out_mask: ?*u32) Err {
    return sym(fn (u8, ?*u32) callconv(.c) Err, "ra8_nsc_xspi_status")(instance, out_mask);
}
