//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The seam under the board GPT profile: the two chip GPT adapters, the
//! facades that bind a handle, and the pin router. Routes through `BoardHooks`
//! when installed and falls back directly to `if_ra8_gpt` / `fw_if_api` /
//! `ra8_hal` / `fw_core`.

const gpt = @import("gpt_types.zig");
const hooks = @import("hooks.zig");

const ErrCode = gpt.ErrCode;

const fw_if_abi = @import("fw_if_api").abi;
const if_ra8_gpt = @import("if_ra8_gpt");

pub fn fw_timer_ra8_iface() *const gpt.TimerIface {
    if (hooks.get().fw_timer_ra8_iface) |cb| return cb();
    return @ptrCast(@alignCast(if_ra8_gpt.timer.iface()));
}
pub fn fw_pwm_ra8_iface() *const gpt.PwmIface {
    if (hooks.get().fw_pwm_ra8_iface) |cb| return cb();
    return @ptrCast(@alignCast(if_ra8_gpt.pwm.iface()));
}
pub fn fw_timer_bind(tmr: *gpt.FwTimer, iface: *const gpt.TimerIface, ctx: ?*anyopaque) ErrCode {
    if (hooks.get().fw_timer_bind) |cb| return cb(tmr, iface, ctx);
    return fw_if_abi.fw_timer_bind(tmr, iface, ctx);
}
pub fn fw_pwm_bind(pwm: *gpt.FwPwm, iface: *const gpt.PwmIface, ctx: ?*anyopaque) ErrCode {
    if (hooks.get().fw_pwm_bind) |cb| return cb(pwm, iface, ctx);
    return fw_if_abi.fw_pwm_bind(pwm, iface, ctx);
}
pub fn ra8_pfs_route_peripheral(pin: u16, psel: u8, owner: [*:0]const u8) ErrCode {
    if (hooks.get().pfs_route_peripheral) |cb| return cb(pin, psel, owner);
    return @import("ra8_hal").gpio.pfsRoutePeripheral(pin, psel, owner);
}
pub fn ra8_pin_validator_release(pin: u16) ErrCode {
    if (hooks.get().pin_validator_release) |cb| return cb(pin);
    return @import("fw_core").pin_validator.release(pin);
}
