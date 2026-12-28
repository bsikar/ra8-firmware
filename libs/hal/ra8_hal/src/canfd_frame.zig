//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `canfd_frame` (kept external symbols only; pure-Zig implementation in `direct/canfd_frame.zig`).

const impl = @import("direct/canfd_frame.zig");
const frame = @import("internal/canfd_frame.zig");

export fn ra8_canfd_transmit(channel: u8, f: ?*const frame.Frame) u16 {
    return impl.ra8_canfd_transmit(channel, f);
}

export fn ra8_canfd_receive(channel: u8, out: ?*frame.Frame) u16 {
    return impl.ra8_canfd_receive(channel, out);
}
