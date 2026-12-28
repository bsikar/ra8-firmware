//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive root for `if_ra8_gpt`, the RA8 GPT32 adapters behind the neutral
//! `fw_if_timer` and `fw_if_pwm` ports. Temporary C-ABI compatibility exports
//! are isolated in `compat_exports.zig`.

const timer_ra8 = @import("timer_ra8");
const pwm_ra8 = @import("pwm_ra8");
const compat = @import("compat_exports.zig");

comptime {
    _ = compat.Export(timer_ra8, pwm_ra8);
}

test {
    _ = @import("claim");
}
