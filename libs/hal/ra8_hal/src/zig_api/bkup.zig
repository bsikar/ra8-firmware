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
pub const EventFn = *const fn (ctx: ?*anyopaque, tamper_flags: u8) void;

pub const ra8_bkup_init = @import("../bkup.zig").ra8_bkup_init;
pub const ra8_bkup_deinit = @import("../bkup.zig").ra8_bkup_deinit;
pub const ra8_bkup_cold_start_init = @import("../bkup.zig").ra8_bkup_cold_start_init;
pub const ra8_bkup_warm_start_check = @import("../bkup.zig").ra8_bkup_warm_start_check;
pub const ra8_bkup_no_switch_init = @import("../bkup.zig").ra8_bkup_no_switch_init;
pub const ra8_bkup_get_status = @import("../bkup.zig").ra8_bkup_get_status;
pub const ra8_bkup_clear_status = @import("../bkup.zig").ra8_bkup_clear_status;
pub const ra8_bkup_read_word = @import("../bkup.zig").ra8_bkup_read_word;
pub const ra8_bkup_write_word = @import("../bkup.zig").ra8_bkup_write_word;
pub const ra8_bkup_read_byte = @import("../bkup.zig").ra8_bkup_read_byte;
pub const ra8_bkup_write_byte = @import("../bkup.zig").ra8_bkup_write_byte;
pub const ra8_bkup_zero_all = @import("../bkup.zig").ra8_bkup_zero_all;
const tamper_unit = @import("../bkup_tamper.zig");
pub const ra8_bkup_tamper_init = tamper_unit.ra8_bkup_tamper_init;
pub const ra8_bkup_tamper_disable = tamper_unit.ra8_bkup_tamper_disable;
pub const ra8_bkup_read_input = tamper_unit.ra8_bkup_read_input;
pub const ra8_bkup_set_input_enable = tamper_unit.ra8_bkup_set_input_enable;
pub const ra8_bkup_set_voltage_monitor = @import("../bkup.zig").ra8_bkup_set_voltage_monitor;
pub const ra8_bkup_get_voltage_monitor_enabled = @import("../bkup.zig").ra8_bkup_get_voltage_monitor_enabled;
const sec_unit = @import("../bkup_security.zig");
pub const ra8_bkup_security_apply = sec_unit.ra8_bkup_security_apply;
pub const ra8_bkup_security_get = sec_unit.ra8_bkup_security_get;
pub const ra8_bkup_attach_handler = @import("../bkup.zig").ra8_bkup_attach_handler;
pub const ra8_bkup_isr_handle = @import("../bkup.zig").ra8_bkup_isr_handle;
pub const ra8_bkup_dispatch = @import("../bkup.zig").ra8_bkup_dispatch;

pub const init = ra8_bkup_init;
pub const deinit = ra8_bkup_deinit;
pub const coldStartInit = ra8_bkup_cold_start_init;
pub const warmStartCheck = ra8_bkup_warm_start_check;
pub const noSwitchInit = ra8_bkup_no_switch_init;
pub const getStatus = ra8_bkup_get_status;
pub const clearStatus = ra8_bkup_clear_status;
pub const readWord = ra8_bkup_read_word;
pub const writeWord = ra8_bkup_write_word;
pub const readByte = ra8_bkup_read_byte;
pub const writeByte = ra8_bkup_write_byte;
pub const zeroAll = ra8_bkup_zero_all;
pub const setVoltageMonitor = ra8_bkup_set_voltage_monitor;
pub const getVoltageMonitorEnabled = ra8_bkup_get_voltage_monitor_enabled;
pub const attachHandler = ra8_bkup_attach_handler;
pub const isrHandle = ra8_bkup_isr_handle;
pub const dispatch = ra8_bkup_dispatch;
pub const securityApply = ra8_bkup_security_apply;
pub const securityGet = ra8_bkup_security_get;
pub const tamperInit = ra8_bkup_tamper_init;
pub const tamperDisable = ra8_bkup_tamper_disable;
pub const readInput = ra8_bkup_read_input;
pub const setInputEnable = ra8_bkup_set_input_enable;
