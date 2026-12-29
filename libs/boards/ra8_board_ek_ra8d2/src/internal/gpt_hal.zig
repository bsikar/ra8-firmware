//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The seam under the board GPT profile: the two chip GPT adapters, the
//! facades that bind a handle, and the pin router. Declared apart from
//! `hal.zig` so a host suite fakes exactly these and nothing else.

const builtin = @import("builtin");
const gpt = @import("gpt_types.zig");

const ErrCode = gpt.ErrCode;

const fw_if_abi = @import("fw_if_api").abi;
const if_gpt_abi = @import("if_ra8_gpt").abi;
pub fn fw_timer_ra8_iface() *const gpt.TimerIface {
    return @ptrCast(@alignCast(if_gpt_abi.fw_timer_ra8_iface()));
}
pub fn fw_pwm_ra8_iface() *const gpt.PwmIface {
    return @ptrCast(@alignCast(if_gpt_abi.fw_pwm_ra8_iface()));
}
pub fn fw_timer_bind(tmr: *gpt.FwTimer, iface: *const gpt.TimerIface, ctx: ?*anyopaque) ErrCode {
    return fw_if_abi.fw_timer_bind(tmr, iface, ctx);
}
pub fn fw_pwm_bind(pwm: *gpt.FwPwm, iface: *const gpt.PwmIface, ctx: ?*anyopaque) ErrCode {
    return fw_if_abi.fw_pwm_bind(pwm, iface, ctx);
}
pub fn ra8_pfs_route_peripheral(pin: u16, psel: u8, owner: [*:0]const u8) ErrCode {
    if (comptime builtin.is_test and !@import("build_config").has_ra8_io) {
        return @extern(*const fn (u16, u8, [*:0]const u8) callconv(.c) ErrCode, .{ .name = "ra8_pfs_route_peripheral" })(pin, psel, owner);
    }
    return @import("ra8_hal").abi.ra8_pfs_route_peripheral(pin, psel, owner);
}
pub const ra8_pin_validator_release = @import("fw_core").pin_validator.release;
