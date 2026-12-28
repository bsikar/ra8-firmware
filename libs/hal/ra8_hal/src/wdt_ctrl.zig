//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `wdt_ctrl` (kept external symbols only; pure-Zig implementation in `direct/wdt_ctrl.zig`).

const impl = @import("direct/wdt_ctrl.zig");
const ctrl = @import("internal/wdt_ctrl.zig");

export fn ra8_wdt_init(cfg_ptr: ?*const ctrl.Cfg) u16 {
    return impl.ra8_wdt_init(cfg_ptr);
}

export fn ra8_wdt_refresh_deferred() void {
    impl.ra8_wdt_refresh_deferred();
}

export fn ra8_wdt_refresh_for(which: u8) u16 {
    return impl.ra8_wdt_refresh_for(which);
}

export fn ra8_wdt_clear_status() u16 {
    return impl.ra8_wdt_clear_status();
}

export fn ra8_wdt_get_counter(out_count: ?*u16) u16 {
    return impl.ra8_wdt_get_counter(out_count);
}
