//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `reset` (kept external symbols only; pure-Zig implementation in `direct/reset.zig`).

const impl = @import("direct/reset.zig");
const rs = @import("internal/reset.zig");

export fn ra8_reset_init() u16 {
    return impl.ra8_reset_init();
}

export fn ra8_reset_test_only_reset_state() void {
    impl.ra8_reset_test_only_reset_state();
}

export fn ra8_reset_get_cause(out: ?*u8) u16 {
    return impl.ra8_reset_get_cause(out);
}

export fn ra8_reset_get_raw(out: ?*rs.Raw) u16 {
    return impl.ra8_reset_get_raw(out);
}

export fn ra8_reset_clear_cause(mask: u32) u16 {
    return impl.ra8_reset_clear_cause(mask);
}

export fn ra8_reset_software_reset() void {
    impl.ra8_reset_software_reset();
}
