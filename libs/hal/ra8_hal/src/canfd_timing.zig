//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `canfd_timing` (kept external symbols only; pure-Zig implementation in `direct/canfd_timing.zig`).

const impl = @import("direct/canfd_timing.zig");

export fn ra8_canfd_set_bitrate(channel: u8, bitrate_bps: u32, data_bitrate_bps: u32) u16 {
    return impl.ra8_canfd_set_bitrate(channel, bitrate_bps, data_bitrate_bps);
}
