//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for stateless `xspi_read` forwarding to `direct/xspi_read.zig`.

const impl = @import("direct/xspi_read.zig");

export fn ra8_xspi_flash_read(instance: u8, flash_addr: u32, buf: ?[*]u8, len: u32) u16 {
    return impl.ra8_xspi_flash_read(instance, flash_addr, buf, len);
}
