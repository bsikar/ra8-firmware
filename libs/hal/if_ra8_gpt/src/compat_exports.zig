//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Temporary C-ABI compatibility exports for `if_ra8_gpt`.
//!
//! W5C wiring note:
//! - In `build/workspace/custom_pkgs.zig` (`buildIfRa8Gpt`), wire `fw_if_api`,
//!   `ra8_hal`, `timer_ra8`, and `pwm_ra8` into the `if_ra8_gpt` Zig module so
//!   `src/if_ra8_gpt.zig` calls `timer_ra8.ifacePtr()` / `pwm_ra8.ifacePtr()`
//!   directly without `@extern`, migrate `tests/support/zig/core_if_api.zig` +
//!   `tests/if/` to import `if_ra8_gpt`, and delete this file.

pub fn Export(comptime timer: type, comptime pwm: type) type {
    return struct {
        pub export fn fw_timer_ra8_iface() callconv(.c) *const timer.Iface {
            return timer.ifacePtr();
        }

        pub export fn fw_timer_ra8_bind(tmr: ?*timer.Timer) callconv(.c) u16 {
            return timer.bind(tmr);
        }

        pub export fn fw_timer_ra8_open_capture(ch: timer.Ch, period: u32, source_mask: u32) callconv(.c) u16 {
            return timer.openCapture(ch, period, source_mask);
        }

        pub export fn fw_pwm_ra8_iface() callconv(.c) *const pwm.Iface {
            return pwm.ifacePtr();
        }

        pub export fn fw_pwm_ra8_bind(p: ?*pwm.Pwm) callconv(.c) u16 {
            return pwm.bind(p);
        }
    };
}
