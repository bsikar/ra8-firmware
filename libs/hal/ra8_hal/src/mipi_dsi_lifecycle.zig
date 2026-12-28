//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `mipi_dsi_lifecycle` (kept external symbols only; pure-Zig implementation in `direct/mipi_dsi_lifecycle.zig`).

const common = @import("hal_common.zig");
const impl = @import("direct/mipi_dsi_lifecycle.zig");
const lc = @import("internal/mipi_dsi_lifecycle.zig");

pub const ra8_mipi_dsi_event_fn_slot = common.SharedVar(?*const anyopaque, "__ra8_hal_mipi_dsi_lifecycle_ra8_mipi_dsi_event_fn", null);
pub const ra8_mipi_dsi_event_ctx_slot = common.SharedVar(?*anyopaque, "__ra8_hal_mipi_dsi_lifecycle_ra8_mipi_dsi_event_ctx", null);
pub const ra8_mipi_dsi_pending_rx_buffer_slot = common.SharedVar(?[*]u8, "__ra8_hal_mipi_dsi_lifecycle_ra8_mipi_dsi_pending_rx_buffer", null);
pub const ra8_mipi_dsi_pending_rx_len_slot = common.SharedVar(u16, "__ra8_hal_mipi_dsi_lifecycle_ra8_mipi_dsi_pending_rx_len", 0);
pub const ra8_mipi_dsi_mod_initialized_slot = common.SharedVar(bool, "__ra8_hal_mipi_dsi_lifecycle_ra8_mipi_dsi_mod_initialized", false);

pub fn ra8_mipi_dsi_init(cfg: ?*const lc.Config) u16 {
    return impl.ra8_mipi_dsi_init(cfg);
}
