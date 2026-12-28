//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `if_ra8_gpt` (zero `export fn` / `extern fn` emissions).
//! W5C wiring note: wire `fw_if_api`, `ra8_hal`, `timer_ra8`, and `pwm_ra8`
//! into `if_ra8_gpt` in `build/workspace/custom_pkgs.zig` to remove `@extern`.

pub const abi = struct {
    pub fn fw_timer_ra8_iface() *const anyopaque {
        const sym = @extern(*const fn () callconv(.c) *const anyopaque, .{
            .name = "fw_timer_ra8_iface",
        });
        return sym();
    }

    pub fn fw_pwm_ra8_iface() *const anyopaque {
        const sym = @extern(*const fn () callconv(.c) *const anyopaque, .{
            .name = "fw_pwm_ra8_iface",
        });
        return sym();
    }
};
