//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for `ra8_hal` On-Chip Voltage Regulator (VREG / LDO / DCDC).

const impl = @import("../internal/vreg.zig");
const unit = @import("../vreg.zig");

pub const Cfg = impl.Cfg;
pub const Status = impl.Status;
pub const EventFn = *const fn (ctx: ?*anyopaque, flags: u8) void;

pub const mode_ldo = impl.mode_ldo;
pub const mode_dcdc = impl.mode_dcdc;
pub const lv_p1 = impl.lv_p1;
pub const ocp_off = impl.ocp_off;
pub const ocp_high = impl.ocp_high;
pub const standby_software = impl.standby_software;
pub const standby_max = impl.standby_max;

pub const init = unit.ra8_vreg_init;
pub const deinit = unit.ra8_vreg_deinit;
pub const setMode = unit.ra8_vreg_set_mode;
pub const setVccsel = unit.ra8_vreg_set_vccsel;
pub const setOcp = unit.ra8_vreg_set_ocp;
pub const setFastStartup = unit.ra8_vreg_set_fast_startup;
pub const setLdoBoost = unit.ra8_vreg_set_ldo_boost;
pub const setLvProfile = unit.ra8_vreg_set_lv_profile;
pub const getStatus = unit.ra8_vreg_get_status;
pub const clearStatus = unit.ra8_vreg_clear_status;
pub const reset = unit.ra8_vreg_reset;
pub const enterStandby = unit.ra8_vreg_enter_standby;
pub const enterStop = unit.ra8_vreg_enter_stop;
pub const exitStandby = unit.ra8_vreg_exit_standby;
pub const exitStop = unit.ra8_vreg_exit_stop;
pub const attachHandler = unit.ra8_vreg_attach_handler;
pub const dispatch = unit.ra8_vreg_dispatch;
