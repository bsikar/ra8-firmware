//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Temporary C-ABI compatibility exports for `if_ra8_gpt` (needed by
//! `tests/support/zig/core_if_api.zig` until W5B/W5C).
//!
//! W5C wiring note:
//! - In `build/workspace/custom_pkgs.zig` (`buildIfRa8Gpt`), wire `fw_if_api`,
//!   `ra8_hal`, `timer_ra8`, and `pwm_ra8` into the `if_ra8_gpt` Zig module so
//!   `src/if_ra8_gpt.zig` calls `timer_ra8.ifacePtr()` / `pwm_ra8.ifacePtr()`
//!   directly without `@extern`, migrate `tests/support/zig/core_if_api.zig` +
//!   `tests/if/` to import `if_ra8_gpt`, and delete this file.

const timer_ra8 = @import("timer_ra8");
const pwm_ra8 = @import("pwm_ra8");

pub export fn fw_timer_ra8_iface() callconv(.c) *const timer_ra8.Iface {
    return timer_ra8.ifacePtr();
}

pub export fn fw_timer_ra8_bind(tmr: ?*timer_ra8.Timer) callconv(.c) u16 {
    return timer_ra8.bind(tmr);
}

pub export fn fw_timer_ra8_open_capture(ch: timer_ra8.Ch, period: u32, source_mask: u32) callconv(.c) u16 {
    return timer_ra8.openCapture(ch, period, source_mask);
}

pub export fn fw_pwm_ra8_iface() callconv(.c) *const pwm_ra8.Iface {
    return pwm_ra8.ifacePtr();
}

pub export fn fw_pwm_ra8_bind(pwm: ?*pwm_ra8.Pwm) callconv(.c) u16 {
    return pwm_ra8.bind(pwm);
}
