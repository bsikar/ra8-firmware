//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root for `if_ra8_gpt`, the RA8 GPT32 adapters behind `fw_if_timer` and
//! `fw_if_pwm`.

pub const timer_ra8 = @import("timer_ra8");
pub const pwm_ra8 = @import("pwm_ra8");
pub const claim = @import("claim");

test {
    _ = claim;
}
