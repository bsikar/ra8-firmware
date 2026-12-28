//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `i3c_life` (kept external symbols only; pure-Zig implementation in `direct/i3c_life.zig`).

const common = @import("hal_common.zig");
const impl = @import("direct/i3c_life.zig");
const channel_count = 1;
const Cfg = impl.Cfg;
const Chan = extern struct { initialized: bool = false, mode: u8 = 0 };

pub const ra8_i3c_chan_slot = common.SharedVar([channel_count]Chan, "__ra8_hal_i3c_life_ra8_i3c_chan", .{.{}});

pub fn ra8_i3c_init(channel: u8, cfg: ?*const Cfg) u16 {
    return impl.ra8_i3c_init(channel, cfg);
}

pub fn ra8_i3c_deinit(channel: u8) u16 {
    return impl.ra8_i3c_deinit(channel);
}
