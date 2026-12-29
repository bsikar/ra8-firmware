//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `xspi_events` (kept external symbols only; pure-Zig implementation in `direct/xspi_events.zig`).

const common = @import("hal_common.zig");
const impl = @import("direct/xspi_events.zig");
const ev = @import("internal/xspi_events.zig");

pub var xspi_state: [ev.instance_count]ev.State = @splat(.{});

pub fn ra8_xspi_get_status(instance: u8, out_mask: ?*u32) u16 {
    return impl.ra8_xspi_get_status(instance, out_mask);
}
