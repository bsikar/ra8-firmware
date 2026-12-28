//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `sau` (kept external symbols only; pure-Zig implementation in `direct/sau.zig`).

const impl = @import("direct/sau.zig");
const sau = @import("internal/sau.zig");

export fn ra8_sau_configure(cfg: ?*const sau.Cfg) u16 {
    return impl.ra8_sau_configure(cfg);
}

export fn ra8_sau_is_enabled() bool {
    return impl.ra8_sau_is_enabled();
}

export fn ra8_sau_region_count() u8 {
    return impl.ra8_sau_region_count();
}
