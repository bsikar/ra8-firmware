//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `xspi_reset` (kept external symbols only; pure-Zig implementation in `direct/xspi_reset.zig`).

const impl = @import("direct/xspi_reset.zig");

export fn ra8_xspi_software_reset(instance: u8, cmd_bytes: u8) u16 {
    return impl.ra8_xspi_software_reset(instance, cmd_bytes);
}
