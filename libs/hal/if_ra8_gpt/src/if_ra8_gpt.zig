//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `if_ra8_gpt` (zero `export fn` / `extern fn` emissions).
//! W5C wiring note: wire `timer_ra8` and `pwm_ra8` directly into `if_ra8_gpt`
//! in `build/workspace/custom_pkgs.zig` to remove `@extern`.

const fw_if_api = @import("fw_if_api");

pub const abi = struct {
    pub fn fw_timer_ra8_iface() *const fw_if_api.timer.Iface {
        const sym = @extern(*const fn () callconv(.c) *const fw_if_api.timer.Iface, .{
            .name = "fw_timer_ra8_iface",
        });
        return sym();
    }

    pub fn fw_timer_ra8_bind(tmr: ?*fw_if_api.timer.Timer) u16 {
        const sym = @extern(*const fn (?*fw_if_api.timer.Timer) callconv(.c) u16, .{
            .name = "fw_timer_ra8_bind",
        });
        return sym(tmr);
    }

    pub fn fw_timer_ra8_open_capture(ch: fw_if_api.timer.Ch, period: u32, source_mask: u32) u16 {
        const sym = @extern(*const fn (fw_if_api.timer.Ch, u32, u32) callconv(.c) u16, .{
            .name = "fw_timer_ra8_open_capture",
        });
        return sym(ch, period, source_mask);
    }

    pub fn fw_pwm_ra8_iface() *const fw_if_api.pwm.Iface {
        const sym = @extern(*const fn () callconv(.c) *const fw_if_api.pwm.Iface, .{
            .name = "fw_pwm_ra8_iface",
        });
        return sym();
    }

    pub fn fw_pwm_ra8_bind(pwm: ?*fw_if_api.pwm.Pwm) u16 {
        const sym = @extern(*const fn (?*fw_if_api.pwm.Pwm) callconv(.c) u16, .{
            .name = "fw_pwm_ra8_bind",
        });
        return sym(pwm);
    }
};
