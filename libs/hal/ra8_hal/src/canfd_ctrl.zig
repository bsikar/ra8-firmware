//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `canfd_ctrl` (kept external symbols only; pure-Zig implementation in `direct/canfd_ctrl.zig`).

const impl = @import("direct/canfd_ctrl.zig");

export fn ra8_canfd_set_test_mode(channel: u8, mode: u32) u16 {
    return impl.ra8_canfd_set_test_mode(channel, mode);
}
