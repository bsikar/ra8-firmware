//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `cgc` (kept external symbols only; pure-Zig implementation in `direct/cgc.zig`).

const impl = @import("direct/cgc.zig");

export fn ra8_cgc_init() u16 {
    return impl.ra8_cgc_init();
}

export fn ra8_cgc_npuclk_init() u16 {
    return impl.ra8_cgc_npuclk_init();
}

export fn ra8_cgc_get_clock_hz(id: u8, out_hz: ?*u32) u16 {
    return impl.ra8_cgc_get_clock_hz(id, out_hz);
}
