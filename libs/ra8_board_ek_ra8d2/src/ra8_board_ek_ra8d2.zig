//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `ra8_board_ek_ra8d2` (zero `export fn` emissions).

pub const abi = struct {
    pub extern fn ra8_board_lcd_panel_power_on() callconv(.c) u16;
    pub extern fn ra8_board_glcdc_init(fmt: u8) callconv(.c) u16;
    pub extern fn ra8_board_backlight_init(initial_on: bool) callconv(.c) u32;
    pub extern fn ra8_board_backlight_set(on: bool) callconv(.c) u32;
    pub extern fn ra8_board_backlight_set_brightness(percent: u8) callconv(.c) u32;
    pub extern fn ra8_board_backlight_caps(out_caps: ?*anyopaque) callconv(.c) u32;
    pub extern fn ra8_board_sw_init(sw_id: u8) callconv(.c) u32;
    pub extern fn ra8_board_sw_read(sw_id: u8, out_pressed: *u8) callconv(.c) u32;
    pub extern fn ra8_board_touch_open(cfg: ?*const anyopaque) callconv(.c) u32;
    pub extern fn ra8_board_uart_console_init(baud: u32) callconv(.c) u32;
    pub extern fn ra8_board_uart_console_write(data: ?[*]const u8, len: usize) callconv(.c) u32;
    pub extern fn ra8_board_uart_console_flush() callconv(.c) u32;
    pub extern fn ra8_board_io_expander_set_usbhs_host_mode() callconv(.c) u32;
    pub extern fn ra8_board_clocks_init(out_rates: ?*anyopaque) callconv(.c) u32;
    pub extern fn ra8_board_led_init(led: u8) callconv(.c) u32;
};
