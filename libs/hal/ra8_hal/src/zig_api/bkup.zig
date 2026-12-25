//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for `ra8_hal` VBATT backup domain helpers.

const bkup_mod = @import("../internal/bkup.zig");
const sec_mod = @import("../internal/bkup_security.zig");
const tamper_mod = @import("../internal/bkup_tamper.zig");

pub const vdet_2p80v: u8 = 0;
pub const vdet_2p53v: u8 = 1;
pub const vdet_2p10v: u8 = 2;
pub const vdet_1p95v: u8 = 3;
pub const vdet_1p85v: u8 = 4;
pub const vdet_1p75v: u8 = 5;

pub const source_vbatt: u8 = 0;
pub const source_vcc: u8 = 1;

pub const chan_rtcic0: u8 = 0;
pub const chan_rtcic1: u8 = 1;
pub const chan_rtcic2: u8 = 2;

pub const edge_falling: u8 = 0;
pub const edge_rising: u8 = 1;

pub const nc_width_32768hz: u8 = 0;
pub const nc_width_64hz: u8 = 1;
pub const nc_width_32hz: u8 = 2;
pub const nc_width_16hz: u8 = 3;
pub const nc_width_8hz: u8 = 4;
pub const nc_width_4hz: u8 = 5;
pub const nc_width_2hz: u8 = 6;
pub const nc_width_1hz: u8 = 7;

pub const capture_src_pin: u8 = 0;
pub const capture_src_vbtadf: u8 = 1;

pub const Config = bkup_mod.Config;
pub const Status = bkup_mod.Status;
pub const SecurityConfig = sec_mod.Config;
pub const TamperChanCfg = tamper_mod.ChanCfg;
pub const TamperConfig = tamper_mod.Config;
pub const EventFn = *const fn (ctx: ?*anyopaque, tamper_flags: u8) callconv(.c) void;

pub extern fn ra8_bkup_init(cfg: ?*const Config) callconv(.c) u16;
pub extern fn ra8_bkup_deinit() callconv(.c) u16;
pub extern fn ra8_bkup_cold_start_init(level: u8, timeout_iters: u32) callconv(.c) u16;
pub extern fn ra8_bkup_warm_start_check(needs_reinit: ?*bool, timeout_iters: u32) callconv(.c) u16;
pub extern fn ra8_bkup_no_switch_init(timeout_iters: u32) callconv(.c) u16;
pub extern fn ra8_bkup_get_status(out: ?*Status) callconv(.c) u16;
pub extern fn ra8_bkup_clear_status(mask: u8) callconv(.c) u16;
pub extern fn ra8_bkup_read_word(word_index: u8, out: ?*u32) callconv(.c) u16;
pub extern fn ra8_bkup_write_word(word_index: u8, value: u32) callconv(.c) u16;
pub extern fn ra8_bkup_read_byte(index: u16, out: ?*u8) callconv(.c) u16;
pub extern fn ra8_bkup_write_byte(index: u16, value: u8) callconv(.c) u16;
pub extern fn ra8_bkup_zero_all() callconv(.c) u16;
const tamper_unit = @import("../bkup_tamper.zig");
pub fn ra8_bkup_tamper_init(cfg: ?*const TamperConfig) callconv(.c) u16 {
    return tamper_unit.ra8_bkup_tamper_init(cfg);
}
pub fn ra8_bkup_tamper_disable() callconv(.c) u16 {
    return tamper_unit.ra8_bkup_tamper_disable();
}
pub fn ra8_bkup_read_input(channel: u8, high_out: ?*bool) callconv(.c) u16 {
    return tamper_unit.ra8_bkup_read_input(channel, high_out);
}
pub fn ra8_bkup_set_input_enable(channel: u8, enable: bool) callconv(.c) u16 {
    return tamper_unit.ra8_bkup_set_input_enable(channel, enable);
}
pub extern fn ra8_bkup_set_voltage_monitor(enable: bool) callconv(.c) u16;
pub extern fn ra8_bkup_get_voltage_monitor_enabled(enabled_out: ?*bool) callconv(.c) u16;
const sec_unit = @import("../bkup_security.zig");
pub fn ra8_bkup_security_apply(cfg: ?*const SecurityConfig) callconv(.c) u16 {
    return sec_unit.ra8_bkup_security_apply(cfg);
}
pub fn ra8_bkup_security_get(cfg: ?*SecurityConfig) callconv(.c) u16 {
    return sec_unit.ra8_bkup_security_get(cfg);
}
pub extern fn ra8_bkup_attach_handler(func: ?EventFn, ctx: ?*anyopaque) callconv(.c) u16;
pub extern fn ra8_bkup_isr_handle() callconv(.c) u16;
pub extern fn ra8_bkup_dispatch(tamper_flags: u8) callconv(.c) void;
