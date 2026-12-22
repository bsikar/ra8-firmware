//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `ra8_board_ek_ra8d2` (zero `export fn` emissions).

pub const abi = struct {
    pub extern fn ra8_board_lcd_panel_power_on() callconv(.c) u32;
    pub extern fn ra8_board_glcdc_init(fmt: u8) callconv(.c) u32;
    pub extern fn ra8_board_backlight_init(initial_on: bool) callconv(.c) u16;
    pub extern fn ra8_board_backlight_set(on: bool) callconv(.c) u32;
    pub extern fn ra8_board_backlight_set_brightness(percent: u8) callconv(.c) u16;
    pub extern fn ra8_board_backlight_caps(out_caps: ?*anyopaque) callconv(.c) u16;
    pub extern fn ra8_board_sw_init(sw_id: u8) callconv(.c) u32;
    pub extern fn ra8_board_sw_read(sw_id: u8, out_pressed: *u8) callconv(.c) u32;
    pub extern fn ra8_board_touch_open(cfg: ?*const anyopaque) callconv(.c) u32;
    pub extern fn ra8_board_uart_console_init(baud: u32) callconv(.c) u32;
    pub extern fn ra8_board_uart_console_write(data: ?[*]const u8, len: usize) callconv(.c) u32;
    pub extern fn ra8_board_uart_console_flush() callconv(.c) u32;
    pub extern fn ra8_board_io_expander_set_usbhs_host_mode() callconv(.c) u32;
    pub extern fn ra8_board_clocks_init(out_rates: ?*anyopaque) callconv(.c) u32;
    pub extern fn ra8_board_clock() callconv(.c) *const anyopaque;
    pub extern fn ra8_board_bringup(cfg: ?*const anyopaque, out: ?*anyopaque) callconv(.c) u32;
    pub extern fn ra8_board_uart_console_read(out: ?[*]u8, cap: usize, out_len: ?*usize) callconv(.c) u32;
    pub extern fn ra8_board_led_init(led: u8) callconv(.c) u32;
    pub extern fn ra8_board_led_on(led: u8) callconv(.c) u32;
    pub extern fn ra8_board_led_off(led: u8) callconv(.c) u32;
    pub extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    pub extern fn ra8_board_sw_attach_irq(sw: u8, cb: ?*const fn (?*anyopaque) callconv(.c) void, ctx: ?*anyopaque) callconv(.c) u32;
    pub extern fn ra8_board_get_info(out: ?*anyopaque) callconv(.c) u32;
    pub extern fn ra8_board_shared_ram(out: ?*anyopaque) callconv(.c) u32;
};

const zig_api = @import("zig_api.zig");
pub const pmod1_sci_channel = zig_api.pmod1_sci_channel;
pub const bringup = zig_api.bringup;
pub const clock = zig_api.clock;
pub const info = zig_api.info;
pub const shared_ram = zig_api.shared_ram;
pub const camera = zig_api.camera;
pub const backdrop = zig_api.backdrop;
pub const pdm = zig_api.pdm;
pub const console_stream = zig_api.console_stream;
pub const gpt_profile = zig_api.gpt_profile;
pub const internal = zig_api.internal;
pub const leds = zig_api.leds;
pub const switches = zig_api.switches;
pub const panel = zig_api.panel;
pub const console = zig_api.console;
pub const io_expander = zig_api.io_expander;
pub const usb = zig_api.usb;
pub const audio = zig_api.audio;
pub const ethernet = zig_api.ethernet;
pub const pins = zig_api.pins;
