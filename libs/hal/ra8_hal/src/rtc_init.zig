//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for stateless `rtc_init` forwarding to `direct/rtc_init.zig`.

const impl = @import("direct/rtc_init.zig");

export fn ra8_rtc_init() u16 {
    return impl.ra8_rtc_init();
}

export fn ra8_rtc_clock_init(src: u8) u16 {
    return impl.ra8_rtc_clock_init(src);
}
