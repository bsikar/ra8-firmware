//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `pwr` (kept external symbols only; pure-Zig implementation in `direct/pwr.zig`).

const impl = @import("direct/pwr.zig");

export fn ra8_pwr_init() u16 {
    return impl.ra8_pwr_init();
}

export fn ra8_pwr_get_clock_hz(id: u8, out_hz: ?*u32) u16 {
    return impl.ra8_pwr_get_clock_hz(id, out_hz);
}
