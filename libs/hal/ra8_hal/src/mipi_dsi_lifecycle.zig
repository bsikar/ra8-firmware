//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `mipi_dsi_lifecycle` (kept external symbols only; pure-Zig implementation in `direct/mipi_dsi_lifecycle.zig`).

const impl = @import("direct/mipi_dsi_lifecycle.zig");
const lc = @import("internal/mipi_dsi_lifecycle.zig");

export var ra8_mipi_dsi_event_fn: ?*const anyopaque = null;
export var ra8_mipi_dsi_event_ctx: ?*anyopaque = null;
export var ra8_mipi_dsi_pending_rx_buffer: ?[*]u8 = null;
export var ra8_mipi_dsi_pending_rx_len: u16 = 0;
export var ra8_mipi_dsi_mod_initialized: bool = false;

export fn ra8_mipi_dsi_init(cfg: ?*const lc.Config) u16 {
    return impl.ra8_mipi_dsi_init(cfg);
}
