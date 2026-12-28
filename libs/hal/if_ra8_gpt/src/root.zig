//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive root for `if_ra8_gpt`, the RA8 GPT32 adapters behind the neutral
//! `fw_if_timer` and `fw_if_pwm` ports. Temporary C-ABI compatibility exports
//! are isolated in `compat_exports.zig`.

comptime {
    _ = @import("compat_exports.zig");
}

test {
    _ = @import("claim");
}
