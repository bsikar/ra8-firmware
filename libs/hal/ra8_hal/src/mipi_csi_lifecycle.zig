//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `mipi_csi_lifecycle` (kept external symbols only; pure-Zig implementation in `direct/mipi_csi_lifecycle.zig`).

const impl = @import("direct/mipi_csi_lifecycle.zig");
const lc = @import("internal/mipi_csi_lifecycle.zig");

export fn ra8_mipi_csi_init(cfg: ?*const lc.Config) u16 {
    return impl.ra8_mipi_csi_init(cfg);
}
