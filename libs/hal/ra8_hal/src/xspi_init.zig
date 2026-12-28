//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `xspi_init` (kept external symbols only; pure-Zig implementation in `direct/xspi_init.zig`).

const impl = @import("direct/xspi_init.zig");

export fn ra8_xspi_init(instance: u8, mode: u32) u16 {
    return impl.ra8_xspi_init(instance, mode);
}
