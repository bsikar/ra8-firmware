//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `i3c_life` (kept external symbols only; pure-Zig implementation in `direct/i3c_life.zig`).

const impl = @import("direct/i3c_life.zig");
const channel_count = 1;
const Cfg = impl.Cfg;
const Chan = extern struct { initialized: bool = false, mode: u8 = 0 };

export var ra8_i3c_chan: [channel_count]Chan = .{.{}};

export fn ra8_i3c_init(channel: u8, cfg: ?*const Cfg) u16 {
    return impl.ra8_i3c_init(channel, cfg);
}

export fn ra8_i3c_deinit(channel: u8) u16 {
    return impl.ra8_i3c_deinit(channel);
}
