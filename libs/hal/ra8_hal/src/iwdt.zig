//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `iwdt` (kept external symbols only; pure-Zig implementation in `direct/iwdt.zig`).

const impl = @import("direct/iwdt.zig");

pub fn ra8_iwdt_init() u16 {
    return impl.ra8_iwdt_init();
}

pub fn ra8_iwdt_refresh_deferred() void {
    impl.ra8_iwdt_refresh_deferred();
}

pub fn ra8_iwdt_get_status(out_mask: ?*u16) u16 {
    return impl.ra8_iwdt_get_status(out_mask);
}

pub fn ra8_iwdt_clear_status() u16 {
    return impl.ra8_iwdt_clear_status();
}

pub fn ra8_iwdt_get_counter(out_counter: ?*u16) u16 {
    return impl.ra8_iwdt_get_counter(out_counter);
}
